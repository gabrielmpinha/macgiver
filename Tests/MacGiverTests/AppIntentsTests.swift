import XCTest
@testable import MacGiver

final class AppIntentsTests: XCTestCase {
    @MainActor
    func testIntentBridgeDeliversCommandsToTheRunningApp() {
        var received: [MacGiverIntentCommand] = []
        let bridge = MacGiverIntentBridge.shared
        bridge.register { command in
            received.append(command)
        }
        defer { bridge.unregister() }

        bridge.send(.refresh)
        bridge.send(.beginTextExtraction)
        bridge.send(.setKeepAwake(true))

        XCTAssertEqual(received, [.refresh, .beginTextExtraction, .setKeepAwake(true)])
    }
}
