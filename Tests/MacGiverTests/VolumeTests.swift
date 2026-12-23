import CoreAudio
import XCTest
@testable import MacGiver

@MainActor
final class VolumeMixerTests: XCTestCase {
    func testApplicationsAreDiscoveredAndSorted() {
        let provider = AudioApplicationProviderStub(applications: [
            .init(id: 2, name: "Safari", bundleID: "com.apple.Safari", isAudioActive: true),
            .init(id: 1, name: "Music", bundleID: "com.apple.Music", isAudioActive: false)
        ])
        let mixer = AudioMixer(
            applicationProvider: provider,
            engine: AudioProcessMixerStub()
        )

        XCTAssertEqual(mixer.applications.map(\.name), ["Music", "Safari"])
        XCTAssertEqual(mixer.applications.first?.volumePercent, 100)
        XCTAssertEqual(mixer.activeApplicationCount, 1)
        XCTAssertEqual(mixer.applicationSummary, "Safari")
    }

    func testVolumeIsClampedAndForwardedToTheApplicationEngine() {
        let engine = AudioProcessMixerStub()
        let mixer = AudioMixer(
            applicationProvider: AudioApplicationProviderStub(applications: [
                .init(id: 1, name: "Safari", bundleID: "com.apple.Safari", isAudioActive: true)
            ]),
            engine: engine
        )

        mixer.setVolume(1.5, for: 1)

        XCTAssertEqual(engine.volumeWrites.count, 1)
        XCTAssertEqual(engine.volumeWrites.first?.0, 1)
        XCTAssertEqual(engine.volumeWrites.first?.1 ?? 0, 1, accuracy: 0.0001)
        XCTAssertEqual(mixer.applications.first?.volume ?? 0, 1, accuracy: 0.0001)
    }

    func testMuteToggleIsForwardedAndReflectedLocally() {
        let engine = AudioProcessMixerStub()
        let mixer = AudioMixer(
            applicationProvider: AudioApplicationProviderStub(applications: [
                .init(id: 1, name: "Music", bundleID: "com.apple.Music", isAudioActive: true)
            ]),
            engine: engine
        )

        mixer.toggleMute(for: 1)

        XCTAssertEqual(engine.muteWrites.count, 1)
        XCTAssertEqual(engine.muteWrites.first?.0, 1)
        XCTAssertEqual(engine.muteWrites.first?.1, true)
        XCTAssertTrue(mixer.applications.first?.isMuted == true)
    }

    func testNoApplicationsIsNotAnError() {
        let mixer = AudioMixer(
            applicationProvider: AudioApplicationProviderStub(applications: []),
            engine: AudioProcessMixerStub()
        )

        XCTAssertTrue(mixer.applications.isEmpty)
        XCTAssertNil(mixer.message, "An empty list is not an error")
        XCTAssertEqual(mixer.applicationSummary, String(localized: "Nothing playing"))
    }

    func testExistingVolumeIsPreservedAcrossRefresh() {
        let provider = AudioApplicationProviderStub(applications: [
            .init(id: 1, name: "Safari", bundleID: "com.apple.Safari", isAudioActive: true)
        ])
        let mixer = AudioMixer(
            applicationProvider: provider,
            engine: AudioProcessMixerStub()
        )

        mixer.setVolume(0.35, for: 1)
        provider.items = [
            .init(id: 1, name: "Safari", bundleID: "com.apple.Safari", isAudioActive: false)
        ]
        mixer.refresh()

        XCTAssertEqual(mixer.applications.first?.volume ?? 0, 0.35, accuracy: 0.0001)
        XCTAssertFalse(mixer.applications.first?.isAudioActive == true)
    }

    func testLevelsAreRememberedAcrossRelaunchesAndClearedAtFullVolume() throws {
        let defaults = try makeDefaults()
        let store = AudioLevelStore(defaults: defaults)
        func makeMixer(pid: pid_t, engine: AudioProcessMixerStub, observer: TopologyObserverStub) -> AudioMixer {
            AudioMixer(applicationProvider: AudioApplicationProviderStub(applications: [
                .init(id: pid, name: "Safari", bundleID: "com.apple.Safari", isAudioActive: true)
            ]), engine: engine, observer: observer, store: store)
        }

        let observer = TopologyObserverStub()
        let first = makeMixer(pid: 1, engine: AudioProcessMixerStub(), observer: observer)
        XCTAssertFalse(observer.isRunning, "Nothing is watched until a level changes")
        first.setVolume(0.35, for: 1)
        XCTAssertTrue(observer.isRunning)

        let engine = AudioProcessMixerStub()
        let relaunched = makeMixer(pid: 7, engine: engine, observer: TopologyObserverStub())
        XCTAssertEqual(relaunched.applications.first?.volume ?? 0, 0.35, accuracy: 0.0001)
        XCTAssertEqual(engine.adjusted, [7])

        relaunched.setVolume(1, for: 7)
        relaunched.refresh()
        XCTAssertTrue(engine.adjusted.isEmpty)
        XCTAssertTrue(store.load().isEmpty)
    }

    func testUnmutingTheLastAppReleasesItsTapWithoutThePanel() async throws {
        let engine = AudioProcessMixerStub(), observer = TopologyObserverStub()
        let mixer = AudioMixer(applicationProvider: AudioApplicationProviderStub(applications: [
            .init(id: 1, name: "Music", bundleID: "com.apple.Music", isAudioActive: true)
        ]), engine: engine, observer: observer)
        mixer.toggleMute(for: 1)
        mixer.refresh()
        XCTAssertEqual(engine.adjusted, [1])
        mixer.toggleMute(for: 1)
        XCTAssertTrue(observer.isRunning, "Device changes still matter until the tap is released")
        for _ in 0..<150 where observer.isRunning { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertFalse(observer.isRunning)
        XCTAssertTrue(engine.adjusted.isEmpty)
    }

    func testOnlyAnExplicitRefreshRetriesAFailedSetup() {
        let engine = AudioProcessMixerStub()
        let mixer = AudioMixer(applicationProvider: AudioApplicationProviderStub(applications: []), engine: engine)
        mixer.refresh()
        XCTAssertEqual(engine.retries, 0)
        mixer.refresh(retryingFailures: true)
        XCTAssertEqual(engine.retries, 1)
    }

    func testTopologyChangesRefreshTheApplications() {
        let provider = AudioApplicationProviderStub(applications: [])
        let observer = TopologyObserverStub()
        let mixer = AudioMixer(applicationProvider: provider, engine: AudioProcessMixerStub(), observer: observer)
        provider.items = [.init(id: 1, name: "Music", bundleID: nil, isAudioActive: true)]
        observer.onChange?()
        XCTAssertEqual(mixer.applications.map(\.name), ["Music"])
    }

    func testHelperProcessesBelongToTheirApplication() {
        let candidates = [
            AudioProcessOwnership.Candidate(id: 1, bundleID: "com.apple.Safari"),
            .init(id: 2, bundleID: "com.google.Chrome"),
            .init(id: 3, bundleID: "com.google.Chrome.canary")
        ]
        func owner(_ pid: pid_t, _ bundleID: String?, responsible: pid_t? = nil) -> pid_t? {
            AudioProcessOwnership.owner(pid: pid, bundleID: bundleID, responsiblePID: responsible, candidates: candidates)
        }
        XCTAssertEqual(owner(1, nil), 1)
        XCTAssertEqual(owner(50, "com.apple.WebKit.GPU", responsible: 1), 1)
        XCTAssertEqual(owner(51, "com.google.Chrome.helper"), 2)
        XCTAssertEqual(owner(52, "com.google.Chrome.canary.helper"), 3)
        XCTAssertNil(owner(53, "com.google.ChromeRemote"))
        XCTAssertNil(owner(54, nil, responsible: 99))
    }

    func testMixdownAddsScalesAndLimits() {
        // Two stereo sources into one interleaved stereo output.
        XCTAssertEqual(mix([[0.5, -0.5, 0.25, 0.25], [0.9, -0.9, 0, 0]], gains: [1, 1], channels: [2], frames: 2),
                       [[1, -1, 0.25, 0.25]])
        XCTAssertEqual(mix([[0.5, 1]], gains: [0.5], channels: [2], frames: 1), [[0.25, 0.5]])
        // Separate buffer per channel, mono, and surround outputs.
        XCTAssertEqual(mix([[0.2, 0.4]], gains: [1], channels: [1, 1], frames: 1), [[0.2], [0.4]])
        XCTAssertEqual(mix([[0.5, 0.25]], gains: [1], channels: [1], frames: 1), [[0.375]])
        XCTAssertEqual(mix([[0.5, 0.25]], gains: [1], channels: [6], frames: 1), [[0.5, 0.25, 0, 0, 0, 0]])
        XCTAssertEqual(mix([[0.5, 0.25]], gains: [0], channels: [2], frames: 1), [[0, 0]])
    }

    /// Runs the realtime mixing steps over stereo sources.
    private func mix(_ sources: [[Float]], gains: [Float], channels: [Int], frames: Int) -> [[Float]] {
        let outputs = AudioBufferList.allocate(maximumBuffers: channels.count)
        defer { free(outputs.unsafeMutablePointer) }
        let storage = channels.map { UnsafeMutableBufferPointer<Float>.allocate(capacity: $0 * frames) }
        defer { storage.forEach { $0.deallocate() } }
        for (index, buffer) in storage.enumerated() {
            buffer.initialize(repeating: .nan)
            outputs[index] = AudioBuffer(mNumberChannels: UInt32(channels[index]),
                                         mDataByteSize: UInt32(buffer.count * MemoryLayout<Float>.size),
                                         mData: UnsafeMutableRawPointer(buffer.baseAddress))
        }
        AudioMixdown.clear(outputs)
        for (source, gain) in zip(sources, gains) {
            var samples = source
            samples.withUnsafeMutableBytes { bytes in
                AudioMixdown.add(AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress),
                                 gain: gain, to: outputs)
            }
        }
        AudioMixdown.limit(outputs)
        return storage.map(Array.init)
    }

    private func makeDefaults() throws -> UserDefaults {
        let name = "VolumeMixerTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return defaults
    }
}

@MainActor
private final class TopologyObserverStub: AudioTopologyObserving {
    var onChange: (() -> Void)?
    var isRunning = false
    func start() { isRunning = true }
    func stop() { isRunning = false }
}


@MainActor
private final class AudioApplicationProviderStub: AudioApplicationProviding {
    var items: [AudioApplicationInfo]

    init(applications: [AudioApplicationInfo]) {
        self.items = applications
    }

    func applications() -> [AudioApplicationInfo] {
        items
    }
}

@MainActor
private final class AudioProcessMixerStub: AudioProcessMixingProviding {
    var message: String?
    var adjusted: [pid_t] = []
    var volumeWrites: [(pid_t, Float)] = []
    var muteWrites: [(pid_t, Bool)] = []

    var retries = 0
    func allowRetry() { retries += 1 }
    func stop() { adjusted = [] }

    func updateApplications(_ applications: [AudioApplication]) {
        adjusted = applications.filter(\.isAdjusted).map(\.id)
    }

    func setVolume(_ volume: Float, for applicationID: pid_t) {
        volumeWrites.append((applicationID, volume))
    }

    func setMuted(_ muted: Bool, for applicationID: pid_t) {
        muteWrites.append((applicationID, muted))
    }
}
