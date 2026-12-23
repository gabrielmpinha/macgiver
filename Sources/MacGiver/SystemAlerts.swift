import Combine
import Foundation
import UserNotifications

@MainActor
protocol AlertDelivering: AnyObject {
    func requestAuthorization() async -> Bool
    func deliver(identifier: String, title: String, body: String) async
    func remove(identifiers: [String])
}

@MainActor
final class UserNotificationAlerts: NSObject, AlertDelivering, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()

    override init() {
        super.init()
        center.delegate = self
    }

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func deliver(identifier: String, title: String, body: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
    }

    func remove(identifiers: [String]) {
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    /// macOS hides alerts from the active app unless it asks to show them.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

/// Fires once when a value crosses its limit and rearms only after a clear
/// recovery, so a value hovering at the limit does not repeat the alert.
struct AlertThreshold {
    let limit: Double
    let recovery: Double
    private(set) var isTriggered = false

    init(limit: Double, recovery: Double) {
        self.limit = limit
        self.recovery = recovery
    }

    mutating func update(_ value: Double) -> Bool {
        guard value.isFinite else { return false }
        let alertsBelow = limit < recovery
        if isTriggered {
            if alertsBelow ? value >= recovery : value <= recovery { isTriggered = false }
            return false
        }
        isTriggered = alertsBelow ? value <= limit : value >= limit
        return isTriggered
    }

    mutating func reset() { isTriggered = false }
}

@MainActor
final class SystemAlerts: ObservableObject {
    static let defaultsKey = "alerts.enabled"

    @Published private(set) var isEnabled: Bool
    @Published private(set) var isDenied = false

    private enum Kind: String, CaseIterable {
        case batteryLow = "com.macgiver.alert.battery-low"
        case storageLow = "com.macgiver.alert.storage-low"
    }

    private let delivery: any AlertDelivering
    private let defaults: UserDefaults
    private var battery = AlertThreshold(limit: 20, recovery: 25)
    private var storage = AlertThreshold(limit: 90, recovery: 87)
    private var subscriptions: Set<AnyCancellable> = []

    init(batteryMonitor: BatteryMonitor, storageMonitor: StorageMonitor,
         delivery: any AlertDelivering, defaults: UserDefaults = .standard) {
        self.delivery = delivery
        self.defaults = defaults
        isEnabled = defaults.bool(forKey: Self.defaultsKey)
        batteryMonitor.$reading.sink { [weak self] in self?.check($0) }.store(in: &subscriptions)
        storageMonitor.$reading.sink { [weak self] in self?.check($0) }.store(in: &subscriptions)
    }

    func setEnabled(_ enabled: Bool) async {
        if enabled {
            isDenied = !(await delivery.requestAuthorization())
            isEnabled = !isDenied
        } else {
            isDenied = false
            isEnabled = false
            delivery.remove(identifiers: Kind.allCases.map(\.rawValue))
        }
        defaults.set(isEnabled, forKey: Self.defaultsKey)
        battery.reset()
        storage.reset()
    }

    private func check(_ reading: BatteryReading) {
        guard isEnabled, reading.availability == .available, let percent = reading.percent else { return }
        guard reading.externalPower != true else {
            battery.reset()
            return
        }
        guard battery.update(percent) else { return }
        send(.batteryLow, title: String(localized: "Battery low"),
             body: String(localized: "\(reading.percentText) left. Connect your Mac to power."))
    }

    private func check(_ reading: StorageReading) {
        guard isEnabled, let percent = reading.usedPercent, storage.update(percent) else { return }
        send(.storageLow, title: String(localized: "Storage almost full"),
             body: String(localized: "\(reading.freeText) available on the startup disk."))
    }

    private func send(_ kind: Kind, title: String, body: String) {
        Task { [delivery] in await delivery.deliver(identifier: kind.rawValue, title: title, body: body) }
    }
}
