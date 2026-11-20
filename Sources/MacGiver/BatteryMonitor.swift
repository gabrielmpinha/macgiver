import AppKit
import Combine
import Foundation

enum HistoryPersistenceLocation {
    static let applicationDirectoryName = "com.macgiver.app"

    static func fileURL(named fileName: String, fileManager: FileManager = .default) -> URL {
        let applicationSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        return applicationSupport
            .appendingPathComponent(applicationDirectoryName, isDirectory: true)
            .appendingPathComponent(fileName, isDirectory: false)
    }
}

enum HistoryJSON {
    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return decoder
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}

struct BatteryHistoryStore: Sendable {
    private static let currentVersion = 1
    private static let fileName = "battery-history.json"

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
        let samples: [BatterySample]
    }

    func load() async -> [BatterySample]? {
        let fileURL = self.fileURL
        return await Task.detached(priority: .utility) {
            guard let data = try? Data(contentsOf: fileURL),
                  let archive = try? HistoryJSON.decoder().decode(Archive.self, from: data) else {
                return nil
            }

            // Keep the version switch explicit so future formats can migrate
            // without changing the monitor or the graph-facing sample API.
            switch archive.version {
            case Self.currentVersion:
                return archive.samples
            default:
                return nil
            }
        }.value
    }

    func save(_ samples: [BatterySample]) async {
        let fileURL = self.fileURL
        await Task.detached(priority: .utility) {
            let archive = Archive(version: Self.currentVersion, samples: samples)
            guard let data = try? HistoryJSON.encoder().encode(archive) else { return }
            do {
                try FileManager.default.createDirectory(
                    at: fileURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try data.write(to: fileURL, options: .atomic)
            } catch {
                // A metrics history is best-effort. The app remains usable if
                // the disk is unavailable, read-only, or the file is invalid.
            }
        }.value
    }
}

@MainActor
final class BatteryMonitor: ObservableObject {
    @Published private(set) var reading = BatteryReading()
    @Published private(set) var history = BatteryHistory()
    private var samplingTask: Task<Void, Never>?
    private var historyLoadTask: Task<Void, Never>?
    private var persistenceTask: Task<Void, Never>?
    private var pendingPersistence: [BatterySample]?
    private var lastPersistenceDate: Date?
    private var wakeObserver: AnyCancellable?
    private let readBattery: () -> BatteryReading
    private let historyStore: BatteryHistoryStore
    private let persistenceDebounce: Duration
    private let minimumPersistenceInterval: TimeInterval
    private let now: () -> Date

    init(
        startAutomatically: Bool = true,
        readBattery: @escaping () -> BatteryReading = BatteryHardware.read,
        historyStore: BatteryHistoryStore = BatteryHistoryStore(),
        persistenceDebounce: Duration = .seconds(2),
        minimumPersistenceInterval: TimeInterval = 30,
        now: @escaping () -> Date = Date.init
    ) {
        self.readBattery = readBattery
        self.historyStore = historyStore
        self.persistenceDebounce = persistenceDebounce
        self.minimumPersistenceInterval = minimumPersistenceInterval
        self.now = now
        restoreHistory()
        guard startAutomatically else { return }
        refreshBattery()
        samplingTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(5)) } catch { break }
                self?.refreshBattery()
            }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.history.startNewSegment()
                    self?.refreshBattery()
                }
            }
    }

    func refreshBattery() {
        reading = readBattery()
        history.append(reading)
        schedulePersistence()
    }

    private func restoreHistory() {
        let historyStore = self.historyStore
        historyLoadTask = Task { [weak self] in
            let persistedSamples = await historyStore.load()
            guard let self, !Task.isCancelled else { return }
            self.history.restore(persistedSamples ?? [], referenceDate: self.now())
            self.historyLoadTask = nil
            if !self.history.samples.isEmpty { self.schedulePersistence() }
        }
    }

    private func schedulePersistence() {
        pendingPersistence = history.samples
        guard persistenceTask == nil else { return }

        let delay: Duration
        if let lastPersistenceDate {
            let remaining = max(0, minimumPersistenceInterval - now().timeIntervalSince(lastPersistenceDate))
            delay = .seconds(remaining)
        } else {
            delay = persistenceDebounce
        }

        persistenceTask = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard let self, let snapshot = self.pendingPersistence else {
                self?.persistenceTask = nil
                return
            }
            self.pendingPersistence = nil
            let historyStore = self.historyStore
            await historyStore.save(snapshot)
            guard !Task.isCancelled else { return }
            self.lastPersistenceDate = self.now()
            self.persistenceTask = nil
            if self.pendingPersistence != nil { self.schedulePersistence() }
        }
    }

    deinit {
        samplingTask?.cancel()
        historyLoadTask?.cancel()
        persistenceTask?.cancel()
    }
}
