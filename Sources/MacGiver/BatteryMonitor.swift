import AppKit
import Combine
import Foundation

@MainActor
final class BatteryMonitor: ObservableObject {
    @Published private(set) var reading = BatteryReading()
    @Published private(set) var history = BatteryHistory()
    private var samplesInDetail = false
    private var samplingTask: Task<Void, Never>?
    private var wakeObserver: AnyCancellable?
    private let readBattery: () -> BatteryReading

    init(startAutomatically: Bool = true, readBattery: @escaping () -> BatteryReading = BatteryHardware.read) {
        self.readBattery = readBattery
        guard startAutomatically else { return }
        refreshBattery()
        startSampling()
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
    }

    /// Samples often while a panel shows the values, and rarely otherwise.
    func setDetailedSampling(_ isDetailed: Bool) {
        guard samplingTask != nil, isDetailed != samplesInDetail else { return }
        samplesInDetail = isDetailed
        if isDetailed { refreshBattery() }
        startSampling()
    }

    private func startSampling() {
        samplingTask?.cancel()
        let interval: Duration = samplesInDetail ? .seconds(5) : .seconds(60)
        samplingTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: interval) } catch { break }
                self?.refreshBattery()
            }
        }
    }

    deinit {
        samplingTask?.cancel()
    }
}
