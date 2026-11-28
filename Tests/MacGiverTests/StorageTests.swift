import XCTest
@testable import MacGiver

final class StorageReadingTests: XCTestCase {
    func testDecodeCalculatesUsedSpaceAndPercentage() {
        let reading = StorageReading.decode(totalBytes: 1_000, freeBytes: 250)

        XCTAssertEqual(reading.availability, .available)
        XCTAssertEqual(reading.usedBytes, 750)
        XCTAssertEqual(reading.usedPercent ?? 0, 75, accuracy: 0.0001)
        XCTAssertEqual(reading.totalBytes, 1_000)
        XCTAssertEqual(reading.freeBytes, 250)
    }

    func testInvalidCapacityValuesRemainUnavailable() {
        for values in [(nil, 1_000), (0, 0), (-1, 0), (1_000, -1), (1_000, 1_001)] as [(Int64?, Int64?)] {
            let reading = StorageReading.decode(totalBytes: values.0, freeBytes: values.1)
            XCTAssertEqual(reading.availability, .unavailable)
            XCTAssertNil(reading.usedBytes)
            XCTAssertNil(reading.usedPercent)
        }
    }

    func testByteFormattingProducesAUnitAndPreservesZero() {
        let oneGigabyte = StorageReading.formatBytes(1_000_000_000)

        XCTAssertTrue(oneGigabyte.contains("GB"), oneGigabyte)
        XCTAssertFalse(StorageReading.formatBytes(0).isEmpty)
    }

    func testHistoryBreaksAcrossMissingMeasurementsAndKeepsRetentionBound() {
        var history = StorageHistory()
        let base = Date(timeIntervalSince1970: 100_000)
        for (offset, freeBytes) in [(0.0, 250), (5, 240), (10, nil), (15, 230), (100, 220)] as [(TimeInterval, Int64?)] {
            history.append(StorageReading.decode(totalBytes: 1_000, freeBytes: freeBytes,
                                                 date: base.addingTimeInterval(offset)))
        }

        let points = history.points(since: base)
        XCTAssertEqual(points.map(\.value), [75, 76, 77, 78])
        XCTAssertEqual(points.map(\.segment), [0, 0, 1, 2])

        history.append(StorageReading.decode(totalBytes: 1_000, freeBytes: 250,
                                             date: base.addingTimeInterval(StorageHistory.retention + 101)))
        XCTAssertEqual(history.samples.count, 1)
    }

    func testShortWakeExplicitlyStartsANewSegment() {
        var history = StorageHistory()
        let base = Date(timeIntervalSince1970: 100_000)
        history.append(StorageReading.decode(totalBytes: 1_000, freeBytes: 500, date: base))
        history.startNewSegment()
        history.append(StorageReading.decode(totalBytes: 1_000, freeBytes: 490, date: base.addingTimeInterval(5)))

        XCTAssertEqual(history.points(since: base).map(\.segment), [0, 1])
    }

    func testHistoryStoreRoundTripsOnlyGraphSamples() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = StorageHistoryStore(directoryURL: directory)
        let base = Date(timeIntervalSince1970: 100_000)
        let samples = [
            StorageSample(date: base, usedPercent: 50, startsSegment: false),
            StorageSample(date: base.addingTimeInterval(5), usedPercent: 51, startsSegment: true)
        ]

        await store.save(samples)

        let loaded = await store.load()
        XCTAssertEqual(loaded?.map(\.date), samples.map(\.date))
        XCTAssertEqual(loaded?.map(\.usedPercent), samples.map(\.usedPercent))
        XCTAssertEqual(loaded?.map(\.startsSegment), samples.map(\.startsSegment))

        let serialized = try String(contentsOf: store.fileURL, encoding: .utf8)
        XCTAssertTrue(serialized.contains("\"version\":1"))
        XCTAssertFalse(serialized.contains("totalBytes"))
        XCTAssertFalse(serialized.contains("freeBytes"))
    }

    func testHistoryStoreIgnoresCorruptedAndUnknownVersions() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = StorageHistoryStore(directoryURL: directory)

        try Data("not-json".utf8).write(to: store.fileURL)
        let corrupted = await store.load()
        XCTAssertNil(corrupted)

        try Data(#"{"version":999,"samples":[]}"#.utf8).write(to: store.fileURL)
        let unknownVersion = await store.load()
        XCTAssertNil(unknownVersion)
    }

    @MainActor
    func testMonitorLoadsHistoryAsynchronouslyAndPersistsInjectedFile() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = StorageHistoryStore(directoryURL: directory)
        let base = Date(timeIntervalSince1970: 100_000)
        await store.save([StorageSample(date: base, usedPercent: 50)])

        let monitor = StorageMonitor(
            startAutomatically: false,
            readStorage: { StorageReading.decode(totalBytes: 1_000, freeBytes: 490, date: base.addingTimeInterval(5)) },
            historyStore: store,
            persistenceDebounce: .zero,
            minimumPersistenceInterval: 0,
            now: { base.addingTimeInterval(5) }
        )
        XCTAssertTrue(monitor.history.samples.isEmpty, "Loading must not happen synchronously in init")

        for _ in 0..<20 {
            await Task.yield()
            if !monitor.history.samples.isEmpty { break }
        }
        XCTAssertEqual(monitor.history.samples.map(\.usedPercent), [50])

        monitor.refreshStorage()
        for _ in 0..<20 { await Task.yield() }
        let persisted = await store.load()
        XCTAssertEqual(persisted?.map(\.usedPercent), [50, 51])
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacGiverStorageTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}
