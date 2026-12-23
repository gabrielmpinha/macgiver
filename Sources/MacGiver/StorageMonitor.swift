import AppKit
import Combine
import Foundation

@MainActor
final class StorageMonitor: ObservableObject {
    @Published private(set) var reading = StorageReading()
    @Published private(set) var history = StorageHistory()

    private var samplesInDetail = false
    private var samplingTask: Task<Void, Never>?
    private var wakeObserver: AnyCancellable?
    private let readStorage: () -> StorageReading

    init(startAutomatically: Bool = true, readStorage: @escaping () -> StorageReading = StorageHardware.read) {
        self.readStorage = readStorage
        guard startAutomatically else { return }
        refreshStorage()
        startSampling()
        wakeObserver = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.history.startNewSegment()
                    self?.refreshStorage()
                }
            }
    }

    func refreshStorage() {
        reading = readStorage()
        history.append(reading)
    }

    /// Samples often while a panel shows the values, and rarely otherwise.
    func setDetailedSampling(_ isDetailed: Bool) {
        guard samplingTask != nil, isDetailed != samplesInDetail else { return }
        samplesInDetail = isDetailed
        if isDetailed { refreshStorage() }
        startSampling()
    }

    private func startSampling() {
        samplingTask?.cancel()
        let interval: Duration = samplesInDetail ? .seconds(5) : .seconds(60)
        samplingTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: interval) } catch { break }
                self?.refreshStorage()
            }
        }
    }

    deinit {
        samplingTask?.cancel()
    }
}
