import AppKit
import Combine
import Foundation
import SwiftUI

struct ClipboardItem: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let date: Date
    let text: String
}

struct ClipboardHistory: Sendable {
    static let maximumItems = 50
    static let maximumUTF8Length = 20_000

    private(set) var items: [ClipboardItem] = []

    @discardableResult
    mutating func add(_ text: String, date: Date = Date(), id: UUID = UUID()) -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              text.utf8.count <= Self.maximumUTF8Length,
              date.timeIntervalSinceReferenceDate.isFinite else {
            return false
        }

        items.removeAll { $0.text == text }
        items.insert(ClipboardItem(id: id, date: date, text: text), at: 0)
        trim()
        return true
    }

    mutating func removeAll() {
        items.removeAll()
    }

    mutating func restore(_ persistedItems: [ClipboardItem]) {
        let currentItems = items
        items.removeAll()

        // Current-session observations win over disk when the same text was
        // captured while the asynchronous restore was still in flight.
        for item in persistedItems.sorted(by: { $0.date > $1.date }) {
            _ = add(item.text, date: item.date, id: item.id)
        }
        for item in currentItems.sorted(by: { $0.date > $1.date }) {
            _ = add(item.text, date: item.date, id: item.id)
        }
        trim()
    }

    private mutating func trim() {
        if items.count > Self.maximumItems {
            items.removeLast(items.count - Self.maximumItems)
        }
    }
}

struct ClipboardHistoryStore: Sendable {
    private static let currentVersion = 1
    private static let fileName = "clipboard-history.json"

    let fileURL: URL

    init() {
        self.fileURL = HistoryPersistenceLocation.fileURL(named: Self.fileName)
    }

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    init(directoryURL: URL) {
        self.init(fileURL: directoryURL.appendingPathComponent(Self.fileName, isDirectory: false))
    }

    private struct Archive: Codable, Sendable {
        let version: Int
        let items: [ClipboardItem]
    }

    func load() async -> [ClipboardItem]? {
        let fileURL = self.fileURL
        return await Task.detached(priority: .utility) {
            guard let data = try? Data(contentsOf: fileURL),
                  let archive = try? HistoryJSON.decoder().decode(Archive.self, from: data),
                  archive.version == Self.currentVersion else {
                return nil
            }
            return archive.items
        }.value
    }

    func save(_ items: [ClipboardItem]) async {
        let fileURL = self.fileURL
        await Task.detached(priority: .utility) {
            let archive = Archive(version: Self.currentVersion, items: items)
            guard let data = try? HistoryJSON.encoder().encode(archive) else { return }
            do {
                try FileManager.default.createDirectory(
                    at: fileURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try data.write(to: fileURL, options: .atomic)
            } catch {
                // Clipboard history is best-effort and must never interrupt
                // the clipboard or the menu-bar utility.
            }
        }.value
    }
}

@MainActor
protocol ClipboardProviding: AnyObject {
    var changeCount: Int { get }
    func string(forType type: NSPasteboard.PasteboardType) -> String?
    func clearContents()
    @discardableResult
    func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool
}

@MainActor
final class SystemClipboardProvider: ClipboardProviding {
    private let pasteboard: NSPasteboard

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    var changeCount: Int { pasteboard.changeCount }

    func string(forType type: NSPasteboard.PasteboardType) -> String? {
        pasteboard.string(forType: type)
    }

    func clearContents() {
        pasteboard.clearContents()
    }

    @discardableResult
    func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool {
        pasteboard.setString(string, forType: type)
    }
}

@MainActor
final class ClipboardHistoryController: ObservableObject {
    @Published private(set) var items: [ClipboardItem] = []

    private var history = ClipboardHistory()
    private var observationTimer: Timer?
    private var lastChangeCount: Int?
    private var loadTask: Task<Void, Never>?
    private let store: ClipboardHistoryStore
    private let clipboard: any ClipboardProviding

    init(
        store: ClipboardHistoryStore = ClipboardHistoryStore(),
        clipboard: any ClipboardProviding = SystemClipboardProvider()
    ) {
        self.store = store
        self.clipboard = clipboard
        loadTask = Task { [weak self] in
            await self?.restorePersistedHistory()
        }
    }

    var itemCountText: String {
        items.count.formatted()
    }

    func startObserving() {
        guard observationTimer == nil else { return }
        lastChangeCount = clipboard.changeCount
        observationTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.captureChangedClipboard()
            }
        }
    }

    func stopObserving() {
        observationTimer?.invalidate()
        observationTimer = nil
    }

    func copy(_ item: ClipboardItem) {
        clipboard.clearContents()
        _ = clipboard.setString(item.text, forType: .string)
        lastChangeCount = clipboard.changeCount
    }

    func clearHistory() {
        history.removeAll()
        publish()
        persist()
    }

    private func restorePersistedHistory() async {
        let persistedItems = await store.load()
        guard !Task.isCancelled else { return }
        history.restore(persistedItems ?? [])
        publish()
    }

    func captureChangedClipboard() {
        let changeCount = clipboard.changeCount
        guard changeCount != lastChangeCount else { return }
        lastChangeCount = changeCount
        guard let text = clipboard.string(forType: .string),
              history.add(text) else { return }
        publish()
        persist()
    }

    private func publish() {
        items = history.items
    }

    private func persist() {
        let snapshot = history.items
        Task { await store.save(snapshot) }
    }
}

struct ClipboardCollapsedSummary: View {
    @EnvironmentObject private var controller: ClipboardHistoryController
    let onExpand: () -> Void

    var body: some View {
        Button(action: onExpand) {
            Image(systemName: "doc.on.clipboard")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(MacGiverPalette.accent)
                .padding(4)
                .background(MacGiverPalette.accent.opacity(0.10), in: Circle())
        }
        .buttonStyle(.plain)
        .help("Manage local clipboard history")
        .accessibilityLabel(Text("Clipboard, \(controller.itemCountText) saved items"))
    }
}

struct ClipboardMenuPanel: View {
    @ObservedObject var controller: ClipboardHistoryController
    let onBack: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(.plain)
                .help("Back to quick controls")
                Text("Clipboard")
                    .font(.headline)
                Spacer()
                Button("Clear") {
                    controller.clearHistory()
                }
                .buttonStyle(.link)
                .disabled(controller.items.isEmpty)
            }

            Label("Stored only on this Mac. Monitoring starts while this panel is open.", systemImage: "lock.shield")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if controller.items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 26))
                        .foregroundStyle(.secondary)
                    Text("No clipboard history yet.")
                        .font(.subheadline.weight(.medium))
                    Text("Copy text while this panel is open to save it here.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(controller.items) { item in
                            ClipboardItemRow(item: item) {
                                controller.copy(item)
                            }
                        }
                    }
                }
                .frame(maxHeight: 450)
            }
        }
        .onAppear { controller.startObserving() }
        .onDisappear { controller.stopObserving() }
    }
}

private struct ClipboardItemRow: View {
    let item: ClipboardItem
    let onCopy: () -> Void

    var body: some View {
        Button(action: onCopy) {
            HStack(alignment: .top, spacing: 8) {
                Text(item.text)
                    .font(.system(size: 12))
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                Image(systemName: "doc.on.doc")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("Copy")
        .accessibilityLabel(Text("Copy (item.text)"))
    }
}
