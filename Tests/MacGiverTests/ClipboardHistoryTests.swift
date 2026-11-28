import AppKit
import XCTest
@testable import MacGiver

@MainActor
final class ClipboardHistoryTests: XCTestCase {
    func testHistoryDeduplicatesAndCapsItems() {
        var history = ClipboardHistory()
        let base = Date(timeIntervalSince1970: 100_000)

        for index in 0..<(ClipboardHistory.maximumItems + 5) {
            XCTAssertTrue(history.add("Item \(index)", date: base.addingTimeInterval(Double(index))))
        }
        XCTAssertEqual(history.items.count, ClipboardHistory.maximumItems)
        XCTAssertFalse(history.items.contains { $0.text == "Item 0" })

        XCTAssertTrue(history.add("Item 20", date: base.addingTimeInterval(100)))
        XCTAssertEqual(history.items.first?.text, "Item 20")
        XCTAssertEqual(history.items.filter { $0.text == "Item 20" }.count, 1)
    }

    func testHistoryRejectsEmptyAndOversizedValues() {
        var history = ClipboardHistory()
        XCTAssertFalse(history.add("   "))
        XCTAssertFalse(history.add(String(repeating: "x", count: ClipboardHistory.maximumUTF8Length + 1)))
        XCTAssertTrue(history.items.isEmpty)
    }

    func testStoreRoundTripsAndIgnoresCorruptArchives() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacGiverClipboardTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ClipboardHistoryStore(directoryURL: directory)
        let item = ClipboardItem(id: UUID(), date: Date(timeIntervalSince1970: 100), text: "hello")

        await store.save([item])
        let loaded = await store.load()
        XCTAssertEqual(loaded, [item])

        try Data("not-json".utf8).write(to: store.fileURL)
        let corrupted = await store.load()
        XCTAssertNil(corrupted)
    }

    func testControllerObservesOnlyChangesAndCopiesOrClears() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacGiverClipboardControllerTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let pasteboard = ClipboardProviderSpy()
        let controller = ClipboardHistoryController(
            store: ClipboardHistoryStore(directoryURL: directory),
            clipboard: pasteboard
        )

        controller.startObserving()
        pasteboard.put("first")
        controller.captureChangedClipboard()
        XCTAssertEqual(controller.items.map(\.text), ["first"])

        controller.copy(controller.items[0])
        XCTAssertEqual(pasteboard.currentText, "first")
        controller.clearHistory()
        XCTAssertTrue(controller.items.isEmpty)
        controller.stopObserving()
    }
}

@MainActor
private final class ClipboardProviderSpy: ClipboardProviding {
    private(set) var currentText: String?
    private(set) var changeCount = 0

    func put(_ text: String) {
        currentText = text
        changeCount += 1
    }

    func string(forType type: NSPasteboard.PasteboardType) -> String? {
        type == .string ? currentText : nil
    }

    func clearContents() {
        currentText = nil
        changeCount += 1
    }

    @discardableResult
    func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool {
        guard type == .string else { return false }
        currentText = string
        changeCount += 1
        return true
    }
}
