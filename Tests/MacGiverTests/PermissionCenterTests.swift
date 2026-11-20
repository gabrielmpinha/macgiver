import Foundation
import XCTest
@testable import MacGiver

@MainActor
final class PermissionCenterTests: XCTestCase {
    func testPrivacySecurityURLsMapToTheExactSystemPanels() {
        XCTAssertEqual(
            MacPermission.screenRecording.settingsURL.absoluteString,
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        )
        XCTAssertEqual(
            MacPermission.audioCapture.settingsURL.absoluteString,
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        )
        XCTAssertEqual(
            MacPermission.accessibility.settingsURL.absoluteString,
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        )
    }

    func testRefreshUsesReadOnlyInjectedStatusAndLeavesAudioUnknown() {
        let screenChecks = CallbackCounter()
        let accessibilityChecks = CallbackCounter()
        let provider = SystemPermissionStatusProvider(
            screenRecordingStatus: {
                screenChecks.increment()
                return true
            },
            accessibilityStatus: {
                accessibilityChecks.increment()
                return false
            }
        )
        let opener = SettingsOpenerSpy()
        let center = PermissionCenter(statusProvider: provider, settingsOpener: opener)

        XCTAssertEqual(center.status(for: .screenRecording), .unknown)
        center.refresh()

        XCTAssertEqual(center.status(for: .screenRecording), .granted)
        XCTAssertEqual(center.status(for: .accessibility), .notGranted)
        XCTAssertEqual(center.status(for: .audioCapture), .unknown)
        XCTAssertEqual(screenChecks.value, 1)
        XCTAssertEqual(accessibilityChecks.value, 1)
        XCTAssertTrue(opener.urls.isEmpty, "Refreshing must never open Settings or request access")
    }

    func testOpenSettingsOnlyInvokesInjectedOpenerForTheRequestedPermission() {
        let opener = SettingsOpenerSpy()
        let center = PermissionCenter(
            statusProvider: StaticPermissionStatusProvider(),
            settingsOpener: opener
        )

        XCTAssertTrue(center.openSettings(for: .accessibility))
        XCTAssertEqual(opener.urls, [MacPermission.accessibility.settingsURL])
    }
}

private struct StaticPermissionStatusProvider: PermissionStatusProviding {
    func status(for permission: MacPermission) -> PermissionStatus { .unknown }
}

private final class CallbackCounter: @unchecked Sendable {
    private(set) var value = 0

    func increment() {
        value += 1
    }
}

@MainActor
private final class SettingsOpenerSpy: SystemSettingsOpening {
    var urls: [URL] = []

    func open(_ url: URL) -> Bool {
        urls.append(url)
        return true
    }
}
