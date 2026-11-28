import AppKit
import Carbon
import Foundation
import XCTest
@testable import MacGiver

final class NotchTests: XCTestCase {
    func testLauncherAndDashboardAttachToTheCameraCutout() throws {
        let frame = CGRect(x: -1500, y: 150, width: 1500, height: 1000)
        let visibleFrame = CGRect(x: -1500, y: 195, width: 1500, height: 920)
        let layout = try XCTUnwrap(NotchLayout(
            frame: frame, visibleFrame: visibleFrame, topInset: 35, notchLeft: -875, notchRight: -675
        ))

        let compact = layout.launcherFrame(preview: false)
        let preview = layout.launcherFrame(preview: true)
        let expanded = layout.dashboardFrame(contentHeight: layout.expandedMaxHeight)
        XCTAssertEqual(compact.minX, -875)
        XCTAssertEqual(compact.maxX, -675)
        XCTAssertEqual(compact.maxY, frame.maxY)
        XCTAssertEqual(compact.minY, 1115 - NotchLayout.launcherLip)
        XCTAssertEqual(preview.maxY, compact.maxY)
        XCTAssertEqual(preview.height, compact.height + NotchLayout.playbackHeight)
        XCTAssertEqual(preview.minX, compact.minX - 120)
        XCTAssertEqual(preview.maxX, compact.maxX + 120)
        XCTAssertEqual(expanded.midX, compact.midX)
        XCTAssertEqual(expanded.maxY, compact.maxY)
        XCTAssertGreaterThanOrEqual(expanded.width, preview.width)

        let wing = CGPoint(x: preview.minX + 10, y: 1125)
        XCTAssertFalse(layout.hoverRegion(preview: false).contains(wing))
        XCTAssertTrue(layout.hoverRegion(preview: true).contains(wing))
        XCTAssertTrue(layout.hoverRegion(preview: false).contains(CGPoint(x: compact.midX, y: 1106)))
        let playbackPoint = CGPoint(x: compact.midX, y: 1095)
        XCTAssertFalse(layout.hoverRegion(preview: false).contains(playbackPoint))
        XCTAssertTrue(layout.hoverRegion(preview: true).contains(playbackPoint))
        XCTAssertFalse(layout.hoverRegion(preview: true).contains(CGPoint(x: compact.midX, y: 1050)))
        let dashboardBody = CGRect(x: expanded.minX, y: expanded.minY,
                                   width: expanded.width, height: expanded.height - layout.notchHeight)
        XCTAssertTrue(visibleFrame.contains(dashboardBody))
    }

    @MainActor
    func testPlaybackCommandsReachTheAddressedProcess() async {
        let events = NSAppleEventManager.shared()
        let receiver = PlaybackEventReceiver()
        for player in NotchMusicPlayer.allCases {
            for command in NotchPlaybackCommand.allCases {
                events.setEventHandler(receiver, andSelector: #selector(PlaybackEventReceiver.receive(_:reply:)),
                                       forEventClass: player.eventClass, andEventID: command.rawValue)
            }
        }
        defer {
            for player in NotchMusicPlayer.allCases {
                for command in NotchPlaybackCommand.allCases {
                    events.removeEventHandler(forEventClass: player.eventClass, andEventID: command.rawValue)
                }
            }
        }

        let process = ProcessInfo.processInfo.processIdentifier
        for player in NotchMusicPlayer.allCases {
            for command in NotchPlaybackCommand.allCases {
                let error = await Task.detached {
                    NotchPlayback.send(command, to: player, processID: process)
                }.value
                XCTAssertNil(error)
                XCTAssertEqual(receiver.lastEvent?.eventClass, player.eventClass)
                XCTAssertEqual(receiver.lastEvent?.eventID, command.rawValue)
            }
        }
    }

    func testFrameAnimationKeepsTheNotchAnchoredWhenReversed() {
        let resting = CGRect(x: 751, y: 1069, width: 208, height: 43)
        let preview = CGRect(x: 679, y: 1069, width: 352, height: 43)
        let expanding = NotchFrameTransition(from: resting, to: preview, duration: 0.15)
        let intermediate = expanding.frame(at: 0.075)
        let reversing = NotchFrameTransition(from: intermediate, to: resting, duration: 0.15)

        XCTAssertEqual(intermediate.midX, resting.midX)
        XCTAssertEqual(intermediate.maxY, resting.maxY)
        XCTAssertEqual(intermediate.width, 280)
        XCTAssertEqual(reversing.frame(at: 0), intermediate)
        XCTAssertEqual(reversing.frame(at: 0.15), resting)
    }

    func testPanelFitsAboveDockOnSmallerDisplay() throws {
        let frame = CGRect(x: 0, y: 0, width: 800, height: 540)
        let visibleFrame = CGRect(x: 0, y: 105, width: 800, height: 409)
        let layout = try XCTUnwrap(NotchLayout(
            frame: frame, visibleFrame: visibleFrame, topInset: 26, notchLeft: 310, notchRight: 490
        ))
        let expanded = layout.dashboardFrame(contentHeight: layout.expandedMaxHeight)
        XCTAssertEqual(expanded.minY, visibleFrame.minY + 12)
        XCTAssertEqual(expanded.maxY, frame.maxY)
    }

    func testDisplayWithoutAValidNotchCannotHostPanel() {
        let frame = CGRect(x: 0, y: 0, width: 1280, height: 800)
        XCTAssertNil(NotchLayout(frame: frame, visibleFrame: frame, topInset: 0, notchLeft: 550, notchRight: 730))
        XCTAssertNil(NotchLayout(frame: frame, visibleFrame: frame, topInset: 35, notchLeft: 730, notchRight: 550))
    }

    func testPlacementDefaultsToMenuBarAndKeepsNotchPreferenceDuringFallback() throws {
        let suite = "MacGiver.NotchTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(AppPlacement.preferred(in: defaults), .menuBar)
        defaults.set("unrecognized", forKey: AppPlacement.defaultsKey)
        XCTAssertEqual(AppPlacement.preferred(in: defaults), .menuBar)

        defaults.set(AppPlacement.notch.rawValue, forKey: AppPlacement.defaultsKey)
        let preference = AppPlacement.preferred(in: defaults)
        XCTAssertEqual(preference.resolved(hasNotch: false), .menuBar)
        XCTAssertEqual(AppPlacement.preferred(in: defaults).resolved(hasNotch: true), .notch)
        XCTAssertEqual(AppPlacement.menuBar.resolved(hasNotch: true), .menuBar)
    }
}

private final class PlaybackEventReceiver: NSObject {
    private let lock = NSLock()
    private var event: (eventClass: AEEventClass, eventID: AEEventID)?

    var lastEvent: (eventClass: AEEventClass, eventID: AEEventID)? {
        lock.withLock { event }
    }

    @objc func receive(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        lock.withLock { self.event = (event.eventClass, event.eventID) }
    }
}
