import Foundation
import XCTest
@testable import MacGiver

final class NotchTests: XCTestCase {
    func testPanelUsesActualNotchCenterAndPreservesItsTopWhenExpanded() throws {
        let frame = CGRect(x: -1500, y: 150, width: 1500, height: 1000)
        let visibleFrame = CGRect(x: -1500, y: 195, width: 1500, height: 920)
        let layout = try XCTUnwrap(NotchLayout(
            frame: frame, visibleFrame: visibleFrame, topInset: 35, notchLeft: -875, notchRight: -675
        ))

        let compact = layout.panelFrame(width: layout.compactWidth, height: NotchLayout.compactHeight)
        let expanded = layout.panelFrame(width: layout.expandedWidth, height: layout.expandedMaxHeight)
        XCTAssertEqual(compact.minX, -875)
        XCTAssertEqual(compact.maxX, -675)
        XCTAssertEqual(compact.maxY, 1115)
        XCTAssertEqual(expanded.midX, compact.midX)
        XCTAssertEqual(expanded.maxY, compact.maxY)
        XCTAssertTrue(visibleFrame.contains(expanded))
    }

    func testPanelFitsAboveDockOnSmallerDisplay() throws {
        let frame = CGRect(x: 0, y: 0, width: 800, height: 540)
        let visibleFrame = CGRect(x: 0, y: 105, width: 800, height: 409)
        let layout = try XCTUnwrap(NotchLayout(
            frame: frame, visibleFrame: visibleFrame, topInset: 26, notchLeft: 310, notchRight: 490
        ))
        let expanded = layout.panelFrame(width: layout.expandedWidth, height: layout.expandedMaxHeight)
        XCTAssertEqual(expanded.minY, visibleFrame.minY + 12)
        XCTAssertEqual(expanded.maxY, visibleFrame.maxY)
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
