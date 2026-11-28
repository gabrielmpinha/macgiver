import Foundation
import UserNotifications
import XCTest
@testable import MacGiver

@MainActor
final class NotificationCoordinatorTests: XCTestCase {
    func testInitializationDoesNotRequestAuthorization() {
        let battery = BatteryMonitor(startAutomatically: false)
        let storage = StorageMonitor(startAutomatically: false)
        let client = NotificationCenterSpy()
        let defaults = makeDefaults()

        _ = SystemNotificationCoordinator(
            batteryMonitor: battery,
            storageMonitor: storage,
            notificationCenter: client,
            defaults: defaults,
            startMonitoring: false
        )

        XCTAssertEqual(client.requestAuthorizationCallCount, 0)
    }

    func testBatteryLowNotificationDeduplicatesUntilRecovery() async {
        var reading = BatteryReading(availability: .available, percent: 50)
        let battery = BatteryMonitor(startAutomatically: false, readBattery: { reading })
        let storage = StorageMonitor(startAutomatically: false)
        let client = NotificationCenterSpy(status: .authorized)
        let defaults = makeDefaults(enabled: true)
        let coordinator = SystemNotificationCoordinator(
            batteryMonitor: battery,
            storageMonitor: storage,
            notificationCenter: client,
            defaults: defaults
        )

        battery.refreshBattery()
        reading.percent = 15
        battery.refreshBattery()
        battery.refreshBattery()
        await settle()
        XCTAssertEqual(client.addedRequests.map(\.identifier), [SystemNotificationKind.batteryLow.identifier])

        reading.percent = 30
        battery.refreshBattery()
        reading.percent = 10
        battery.refreshBattery()
        await settle()
        XCTAssertEqual(client.addedRequests.map(\.identifier), [
            SystemNotificationKind.batteryLow.identifier,
            SystemNotificationKind.batteryLow.identifier
        ])
        XCTAssertTrue(coordinator.notificationsEnabled)
    }

    func testStorageCriticalNotificationDeduplicatesUntilRecovery() async {
        var reading = StorageReading.decode(totalBytes: 1_000, freeBytes: 250)
        let battery = BatteryMonitor(startAutomatically: false)
        let storage = StorageMonitor(startAutomatically: false, readStorage: { reading })
        let client = NotificationCenterSpy(status: .authorized)
        let defaults = makeDefaults(enabled: true)
        let coordinator = SystemNotificationCoordinator(
            batteryMonitor: battery,
            storageMonitor: storage,
            notificationCenter: client,
            defaults: defaults
        )
        XCTAssertTrue(coordinator.notificationsEnabled)

        storage.refreshStorage()
        reading = StorageReading.decode(totalBytes: 1_000, freeBytes: 50)
        storage.refreshStorage()
        storage.refreshStorage()
        await settle()
        XCTAssertEqual(client.addedRequests.map(\.identifier), [SystemNotificationKind.storageCritical.identifier])

        reading = StorageReading.decode(totalBytes: 1_000, freeBytes: 200)
        storage.refreshStorage()
        reading = StorageReading.decode(totalBytes: 1_000, freeBytes: 40)
        storage.refreshStorage()
        await settle()
        XCTAssertEqual(client.addedRequests.count, 2)
    }

    func testAuthorizationFlowEnablesPreferenceOnlyAfterExplicitGrant() async {
        let battery = BatteryMonitor(startAutomatically: false)
        let storage = StorageMonitor(startAutomatically: false)
        let client = NotificationCenterSpy(status: .authorized, requestResult: true)
        let defaults = makeDefaults()
        let coordinator = SystemNotificationCoordinator(
            batteryMonitor: battery,
            storageMonitor: storage,
            notificationCenter: client,
            defaults: defaults,
            startMonitoring: false
        )

        XCTAssertFalse(coordinator.notificationsEnabled)
        await coordinator.requestAuthorization()

        XCTAssertEqual(client.requestAuthorizationCallCount, 1)
        XCTAssertTrue(client.requestedOptions.contains(.alert))
        XCTAssertTrue(coordinator.notificationsEnabled)
        XCTAssertTrue(defaults.bool(forKey: "macgiver.notifications.enabled"))
    }

    func testDisablingNotificationsCancelsOnlyMacGiverAlerts() {
        let battery = BatteryMonitor(startAutomatically: false)
        let storage = StorageMonitor(startAutomatically: false)
        let client = NotificationCenterSpy(status: .authorized)
        let defaults = makeDefaults(enabled: true)
        let coordinator = SystemNotificationCoordinator(
            batteryMonitor: battery,
            storageMonitor: storage,
            notificationCenter: client,
            defaults: defaults,
            startMonitoring: false
        )

        coordinator.disableNotifications()

        let expected = Set(SystemNotificationKind.allCases.map(\.identifier))
        XCTAssertEqual(Set(client.removedPendingIdentifiers), expected)
        XCTAssertEqual(Set(client.removedDeliveredIdentifiers), expected)
        XCTAssertFalse(coordinator.notificationsEnabled)
    }

    private func makeDefaults(enabled: Bool = false) -> UserDefaults {
        let suiteName = "MacGiverNotificationTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(enabled, forKey: "macgiver.notifications.enabled")
        return defaults
    }

    private func settle() async {
        // Notification delivery is intentionally scheduled off the monitor's
        // synchronous Combine callback, so give that main-actor task a small
        // deterministic window to complete.
        try? await Task.sleep(for: .milliseconds(20))
    }
}

@MainActor
private final class NotificationCenterSpy: UserNotificationCenterClient {
    var status: UNAuthorizationStatus
    var requestResult: Bool
    var requestAuthorizationCallCount = 0
    var requestedOptions: UNAuthorizationOptions = []
    var addedRequests: [UNNotificationRequest] = []
    var removedPendingIdentifiers: [String] = []
    var removedDeliveredIdentifiers: [String] = []

    init(status: UNAuthorizationStatus = .notDetermined, requestResult: Bool = false) {
        self.status = status
        self.requestResult = requestResult
    }

    func authorizationStatus() async -> UNAuthorizationStatus { status }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        requestAuthorizationCallCount += 1
        requestedOptions = options
        return requestResult
    }

    func add(_ request: UNNotificationRequest) async throws {
        addedRequests.append(request)
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        removedPendingIdentifiers = identifiers
    }

    func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
        removedDeliveredIdentifiers = identifiers
    }
}
