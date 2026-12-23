import XCTest
@testable import MacGiver

@MainActor
final class HomebrewTests: XCTestCase {
    private static let outdated = """
    {"formulae":[{"name":"user/tap/tool","current_version":"2.0","pinned":false},
                 {"name":"node","current_version":"24.0","pinned":true}],
     "casks":[{"name":"wezterm","current_version":"2.1"}]}
    """

    func testPackagesCombineInstalledAndOutdatedLists() throws {
        let packages = try HomebrewManager.decodePackages(formulae: "tool 1.0\nnode 22.1 22.2\ngit 2.50\n",
                                                          casks: "wezterm 2.0\n", outdated: Self.outdated)
        XCTAssertEqual(packages.map(\.name), ["git", "node", "tool", "wezterm"])
        let byName = Dictionary(uniqueKeysWithValues: packages.map { ($0.name, $0) })
        XCTAssertEqual(byName["tool"]?.fullName, "user/tap/tool")
        XCTAssertEqual(byName["tool"]?.isOutdated, true)
        XCTAssertEqual(byName["node"]?.installedVersion, "22.1, 22.2")
        XCTAssertEqual(byName["node"]?.isPinned, true)
        XCTAssertEqual(byName["node"]?.isOutdated, false, "Homebrew refuses to upgrade a pinned formula")
        XCTAssertEqual(byName["wezterm"]?.kind, .cask)
        XCTAssertThrowsError(try HomebrewManager.decodePackages(formulae: "", casks: "", outdated: "not json"))
    }

    func testWarningsDoNotBreakTheList() async throws {
        let manager = HomebrewManager(executable: try makeBrew())
        await manager.refresh()
        XCTAssertNil(manager.errorMessage)
        XCTAssertTrue(manager.isLoaded)
        XCTAssertEqual(manager.outdatedCount, 2)
    }

    func testFailedIndexUpdateStillListsPackages() async throws {
        let manager = HomebrewManager(executable: try makeBrew(update: "echo offline >&2; exit 1"))
        await manager.refresh(updatingIndex: true)
        XCTAssertEqual(manager.packages.count, 3)
        XCTAssertNotNil(manager.errorMessage)
    }

    func testFailedUpgradeOffersTerminalRetryThatSurvivesClearingTheLog() async throws {
        let manager = HomebrewManager(executable: try makeBrew(upgrade: "echo needs sudo; exit 1"))
        await manager.refresh()
        await manager.upgrade(manager.packages)
        XCTAssertTrue(manager.logText.contains("needs sudo"))
        manager.clearLog()
        XCTAssertEqual(manager.terminalRetryPackages.map(\.name).sorted(), ["tool", "wezterm"])
        XCTAssertFalse(manager.isOperationRunning)
    }

    func testCancellingStopsARunningUpgrade() async throws {
        let manager = HomebrewManager(executable: try makeBrew(upgrade: "echo started; exec sleep 30"))
        await manager.refresh()
        let upgrade = Task { await manager.upgrade(manager.packages) }
        for _ in 0..<200 where !manager.logText.contains("started") { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(manager.isModifyingPackages)
        manager.cancelCurrentOperation()
        await upgrade.value
        XCTAssertFalse(manager.isModifyingPackages)
        XCTAssertEqual(manager.statusMessage, String(localized: "Homebrew operation cancelled"))
        XCTAssertTrue(manager.terminalRetryPackages.isEmpty)
    }

    func testCancellingTheFirstLoadLeavesNothingRunning() async throws {
        let manager = HomebrewManager(executable: try makeBrew(update: "exec sleep 30"))
        let refresh = Task { await manager.refresh(updatingIndex: true) }
        for _ in 0..<200 where !manager.isRefreshing { try await Task.sleep(for: .milliseconds(10)) }
        manager.cancelCurrentOperation()
        await refresh.value
        XCTAssertFalse(manager.isLoaded)
        XCTAssertFalse(manager.isRefreshing)
        XCTAssertNil(manager.errorMessage)
    }

    func testCancellingBeforeLaunchIsSafe() async {
        let command = HomebrewCommand(executable: URL(fileURLWithPath: "/usr/bin/true"), arguments: [],
                                      environment: [:], mergesErrorOutput: false)
        command.cancel()
        do {
            _ = try await command.run()
            XCTFail("A cancelled command must not run")
        } catch { XCTAssertTrue(error is CancellationError) }
    }

    /// Stands in for `brew` and prints a warning the way Homebrew often does.
    private func makeBrew(update: String = "exit 0", upgrade: String = "exit 0") throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("MacGiverTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let script = folder.appendingPathComponent("brew")
        try """
        #!/bin/bash
        echo "Warning: something is deprecated" >&2
        case "$1 $2" in
          "list --formula") printf 'tool 1.0\\nnode 22.1\\n' ;;
          "list --cask") echo 'wezterm 2.0' ;;
          "outdated "*) echo '\(Self.outdated)' ;;
          update*) \(update) ;;
          upgrade*) \(upgrade) ;;
        esac
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return script
    }
}
