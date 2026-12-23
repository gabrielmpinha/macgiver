import Carbon.HIToolbox
import XCTest
@testable import MacGiver

@MainActor
final class ServiceTests: XCTestCase {
    func testReleaseVersionsCompareNumerically() {
        XCTAssertTrue(GitHubReleaseChecker.isVersion("0.1.10", newerThan: "0.1.9"))
        XCTAssertTrue(GitHubReleaseChecker.isVersion("1.0", newerThan: "0.9.9"))
        XCTAssertFalse(GitHubReleaseChecker.isVersion("0.1.36", newerThan: "0.1.36"))
        XCTAssertFalse(GitHubReleaseChecker.isVersion("0.1.3", newerThan: "0.1.35"))
    }

    func testReleaseDecodesWithoutNameOrNotes() throws {
        let json = """
        {"tag_name":"v0.2.0","name":null,"body":null,"html_url":"https://github.com/gabrielmpinha/macgiver/releases/tag/v0.2.0",
         "published_at":"2026-12-01T10:00:00Z","draft":false,"prerelease":false,"assets":[]}
        """
        let release = try GitHubReleaseChecker.decode(Data(json.utf8), status: 200)
        XCTAssertEqual(release.version, "0.2.0")
        XCTAssertNil(release.body)
        XCTAssertThrowsError(try GitHubReleaseChecker.decode(Data(json.utf8), status: 403))
        XCTAssertThrowsError(try GitHubReleaseChecker.decode(Data("{}".utf8), status: 200))
    }

    func testReleaseNotesSplitIntoBlocks() {
        XCTAssertEqual(ReleaseNotes.blocks("## New\r\n\r\n- **Bold** item\n* Other\nPlain"),
                       [.heading("New"), .bullet("**Bold** item"), .bullet("Other"), .paragraph("Plain")])
    }

    func testThresholdFiresOnceUntilRecovery() {
        var battery = AlertThreshold(limit: 20, recovery: 25)
        XCTAssertEqual([50, 20, 19, 22, 20, 25, 20].map { battery.update($0) },
                       [false, true, false, false, false, false, true])
        var storage = AlertThreshold(limit: 90, recovery: 87)
        XCTAssertEqual([89, 90, 95, 88, 91, 87, .nan, 92].map { storage.update($0) },
                       [false, true, false, false, false, false, false, true])
    }

    func testAlertsStayQuietUntilEnabledAndWhilePluggedIn() async throws {
        let name = "ServiceTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        var reading = BatteryReading(availability: .available, percent: 10, state: .discharging, externalPower: false)
        let battery = BatteryMonitor(startAutomatically: false, readBattery: { reading })
        let storage = StorageMonitor(startAutomatically: false, readStorage: { StorageReading() })
        let delivery = DeliveryStub()
        let alerts = SystemAlerts(batteryMonitor: battery, storageMonitor: storage, delivery: delivery, defaults: defaults)

        battery.refreshBattery()
        XCTAssertFalse(alerts.isEnabled)
        delivery.isAuthorized = false
        await alerts.setEnabled(true)
        XCTAssertTrue(alerts.isDenied)
        XCTAssertFalse(alerts.isEnabled)

        delivery.isAuthorized = true
        await alerts.setEnabled(true)
        reading.externalPower = true
        battery.refreshBattery()
        reading.externalPower = false
        battery.refreshBattery()
        battery.refreshBattery()
        for _ in 0..<50 where delivery.delivered.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(delivery.delivered, ["com.macgiver.alert.battery-low"])
    }

    func testShortcutIdentityIgnoresTheLabel() throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: 0, windowNumber: 0,
            context: nil, characters: "&", charactersIgnoringModifiers: "&", isARepeat: false, keyCode: 26
        ))
        XCTAssertEqual(TextExtractorShortcut.recorded(from: event), .defaultValue)
        XCTAssertNotEqual(TextExtractorShortcut(keyCode: 26, modifiers: UInt32(cmdKey)), .defaultValue)
    }

    func testRecognitionPrefersTheUsersLanguages() {
        let supported = ["en-US", "fr-FR", "pt-BR", "es-ES"]
        XCTAssertEqual(TextRecognitionService.preferredLanguages(["pt-PT", "xx", "es-ES"], supported: supported),
                       ["pt-BR", "es-ES", "en-US"])
        XCTAssertEqual(TextRecognitionService.preferredLanguages(["pt-BR"], supported: []), [])
    }

    func testEscapeGoesBackOneLevelAtATime() {
        let router = PanelRouter()
        XCTAssertFalse(router.goBack(), "Escape closes the panel from the overview")
        router.open(.homebrew)
        router.search = "git"
        XCTAssertTrue(router.goBack())
        XCTAssertEqual(router.page, .homebrew)
        XCTAssertTrue(router.goBack())
        XCTAssertNil(router.page)
    }

    func testEveryPermissionOpensItsPrivacyPage() {
        for permission in MacPermission.allCases {
            XCTAssertTrue(permission.settingsURL.absoluteString.contains("Privacy_"), permission.rawValue)
        }
        XCTAssertNil(MacPermission.automation.isGranted)
    }
}

@MainActor
private final class DeliveryStub: AlertDelivering {
    var isAuthorized = true
    var delivered: [String] = []
    func requestAuthorization() async -> Bool { isAuthorized }
    func deliver(identifier: String, title: String, body: String) async { delivered.append(identifier) }
    func remove(identifiers: [String]) {}
}
