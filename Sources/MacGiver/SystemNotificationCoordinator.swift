import Combine
import Foundation
import UserNotifications

@MainActor
protocol UserNotificationCenterClient: AnyObject {
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    func add(_ request: UNNotificationRequest) async throws
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
    func removeDeliveredNotifications(withIdentifiers identifiers: [String])
}

@MainActor
final class SystemUserNotificationCenter: UserNotificationCenterClient {
    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await withCheckedContinuation { continuation in
            center.getNotificationSettings { settings in
                continuation.resume(returning: settings.authorizationStatus)
            }
        }
    }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        try await withCheckedThrowingContinuation { continuation in
            center.requestAuthorization(options: options) { granted, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: granted)
                }
            }
        }
    }

    func add(_ request: UNNotificationRequest) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            center.add(request) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }
}

enum SystemNotificationKind: String, CaseIterable, Sendable {
    case batteryLow = "battery-low"
    case storageCritical = "storage-critical"

    var identifier: String {
        "com.macgiver.notification.\(rawValue)"
    }
}

@MainActor
final class SystemNotificationCoordinator: ObservableObject {
    static let batteryLowThreshold = 20.0
    static let storageCriticalThreshold = 90.0

    @Published private(set) var notificationsEnabled: Bool
    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @Published private(set) var errorMessage: String?

    private enum PreferenceKey {
        static let notificationsEnabled = "macgiver.notifications.enabled"
    }

    private enum BatteryAlertState: Equatable {
        case normal
        case low
    }

    private enum StorageAlertState: Equatable {
        case normal
        case critical
    }

    private let notificationCenter: UserNotificationCenterClient
    private let defaults: UserDefaults
    private var batteryAlertState: BatteryAlertState?
    private var storageAlertState: StorageAlertState?
    private var cancellables = Set<AnyCancellable>()
    private var authorizationStatusTask: Task<Void, Never>?

    init(
        batteryMonitor: BatteryMonitor,
        storageMonitor: StorageMonitor,
        notificationCenter: UserNotificationCenterClient = SystemUserNotificationCenter(),
        defaults: UserDefaults = .standard,
        startMonitoring: Bool = true
    ) {
        self.notificationCenter = notificationCenter
        self.defaults = defaults
        self.notificationsEnabled = defaults.bool(forKey: PreferenceKey.notificationsEnabled)

        guard startMonitoring else { return }
        observe(batteryMonitor: batteryMonitor, storageMonitor: storageMonitor)
        refreshAuthorizationStatus()
    }

    var statusDescription: String {
        if notificationsEnabled {
            return String(localized: "Critical system alerts are enabled.")
        }

        switch authorizationStatus {
        case .denied:
            return String(localized: "Notifications are disabled in System Settings.")
        case .authorized, .provisional, .ephemeral:
            return String(localized: "Notifications are ready when enabled.")
        case .notDetermined:
            return String(localized: "Allow notifications to receive critical alerts while the panel is closed.")
        @unknown default:
            return String(localized: "Notification status is unavailable.")
        }
    }

    func requestAuthorization() async {
        errorMessage = nil

        do {
            let granted = try await notificationCenter.requestAuthorization(options: [.alert, .sound])
            guard !Task.isCancelled else { return }
            authorizationStatus = await notificationCenter.authorizationStatus()
            if granted && isAuthorized(authorizationStatus) {
                defaults.set(true, forKey: PreferenceKey.notificationsEnabled)
                notificationsEnabled = true
            } else {
                notificationsEnabled = false
            }
        } catch {
            guard !Task.isCancelled else { return }
            notificationsEnabled = false
            errorMessage = String(localized: "Notifications could not be enabled.")
        }
    }

    func disableNotifications() {
        notificationsEnabled = false
        defaults.set(false, forKey: PreferenceKey.notificationsEnabled)
        cancelNotifications()
    }

    func cancelNotifications() {
        let identifiers = SystemNotificationKind.allCases.map(\.identifier)
        notificationCenter.removePendingNotificationRequests(withIdentifiers: identifiers)
        notificationCenter.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    private func observe(batteryMonitor: BatteryMonitor, storageMonitor: StorageMonitor) {
        batteryMonitor.$reading
            .sink { [weak self] reading in
                self?.handleBattery(reading)
            }
            .store(in: &cancellables)

        storageMonitor.$reading
            .sink { [weak self] reading in
                self?.handleStorage(reading)
            }
            .store(in: &cancellables)
    }

    private func refreshAuthorizationStatus() {
        authorizationStatusTask?.cancel()
        authorizationStatusTask = Task { [weak self] in
            guard let self else { return }
            let status = await self.notificationCenter.authorizationStatus()
            guard !Task.isCancelled else { return }
            self.authorizationStatus = status
        }
    }

    private func handleBattery(_ reading: BatteryReading) {
        guard reading.availability == .available,
              let percent = reading.percent,
              percent.isFinite else { return }

        let newState: BatteryAlertState = percent <= Self.batteryLowThreshold ? .low : .normal
        let previousState = batteryAlertState
        batteryAlertState = newState

        guard notificationsEnabled,
              previousState == .normal,
              newState == .low else { return }

        let percentText = BatteryReading.formatPercent(percent)
        post(
            kind: .batteryLow,
            title: String(localized: "Battery Low"),
            body: String(localized: "Battery level is low: \(percentText).")
        )
    }

    private func handleStorage(_ reading: StorageReading) {
        guard reading.availability == .available,
              let percent = reading.usedPercent,
              percent.isFinite else { return }

        let newState: StorageAlertState = percent >= Self.storageCriticalThreshold ? .critical : .normal
        let previousState = storageAlertState
        storageAlertState = newState

        guard notificationsEnabled,
              previousState == .normal,
              newState == .critical else { return }

        let percentText = BatteryReading.formatPercent(percent)
        post(
            kind: .storageCritical,
            title: String(localized: "Storage Critical"),
            body: String(localized: "Storage is almost full: \(percentText) used.")
        )
    }

    private func post(kind: SystemNotificationKind, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: kind.identifier, content: content, trigger: nil)

        Task { @MainActor [weak self] in
            guard let self, self.notificationsEnabled else { return }
            do {
                try await self.notificationCenter.add(request)
            } catch {
                self.errorMessage = String(localized: "A notification could not be delivered.")
            }
        }
    }

    private func isAuthorized(_ status: UNAuthorizationStatus) -> Bool {
        switch status {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined, .denied:
            return false
        @unknown default:
            return false
        }
    }
}
