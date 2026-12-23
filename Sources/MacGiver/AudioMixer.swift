import AppKit
import AudioToolbox
import Combine
import CoreAudio
import Foundation

struct AudioApplicationInfo: Identifiable, Equatable {
    let id: pid_t
    let name: String
    let bundleID: String?
    let isAudioActive: Bool
}

struct AudioApplication: Identifiable, Equatable {
    let id: pid_t
    let name: String
    let bundleID: String?
    var volume: Float
    var isMuted: Bool
    let isAudioActive: Bool

    var volumePercent: Int {
        Int((volume * 100).rounded())
    }

    var isAdjusted: Bool { isMuted || volume != 1 }
}

@MainActor
protocol AudioApplicationProviding {
    func applications() -> [AudioApplicationInfo]
}

@MainActor
protocol AudioProcessMixingProviding: AnyObject {
    var message: String? { get }

    /// Reconciles the running taps with the applications' levels.
    func updateApplications(_ applications: [AudioApplication])
    func setVolume(_ volume: Float, for applicationID: pid_t)
    func setMuted(_ muted: Bool, for applicationID: pid_t)
    /// Lets the next update repeat a setup that failed.
    func allowRetry()
    func stop()
}

/// Reports output-device and process changes so adjusted applications keep
/// their level while no MacGiver window is open.
@MainActor
protocol AudioTopologyObserving: AnyObject {
    var onChange: (() -> Void)? { get set }
    func start()
    func stop()
}

/// Remembers levels by bundle identifier, so they survive an application relaunch.
struct AudioLevelStore {
    struct Level: Equatable {
        var volume: Float
        var isMuted: Bool
        var isDefault: Bool { volume == 1 && !isMuted }
    }

    static let defaultsKey = "appVolume.levels"
    let defaults: UserDefaults

    func load() -> [String: Level] {
        (defaults.dictionary(forKey: Self.defaultsKey) ?? [:]).compactMapValues { value in
            guard let entry = value as? [String: Any],
                  let volume = (entry["volume"] as? NSNumber)?.floatValue, (0...1).contains(volume) else { return nil }
            return Level(volume: volume, isMuted: entry["muted"] as? Bool ?? false)
        }
    }

    func save(_ levels: [String: Level]) {
        defaults.set(levels.mapValues { ["volume": $0.volume, "muted": $0.isMuted] as [String: Any] },
                     forKey: Self.defaultsKey)
    }
}

@MainActor
final class AudioMixer: ObservableObject {
    @Published private(set) var applications: [AudioApplication] = []
    @Published private(set) var message: String?

    private let applicationProvider: any AudioApplicationProviding
    private let engine: any AudioProcessMixingProviding
    private let observer: (any AudioTopologyObserving)?
    private let store: AudioLevelStore?
    private var savedLevels: [String: AudioLevelStore.Level]
    private var isObserving = false
    private var pendingRelease: Task<Void, Never>?

    init(
        applicationProvider: any AudioApplicationProviding = SystemAudioApplicationProvider(),
        engine: any AudioProcessMixingProviding = CoreAudioProcessMixer(),
        observer: (any AudioTopologyObserving)? = nil,
        store: AudioLevelStore? = nil
    ) {
        self.applicationProvider = applicationProvider
        self.engine = engine
        self.observer = observer
        self.store = store
        savedLevels = store?.load() ?? [:]
        observer?.onChange = { [weak self] in self?.refresh() }
        refresh()
    }

    var activeApplicationCount: Int {
        applications.filter(\.isAudioActive).count
    }

    var applicationSummary: String {
        let playing = applications.filter(\.isAudioActive).map(\.name)
        return playing.isEmpty ? String(localized: "Nothing playing") : playing.formatted(.list(type: .and))
    }

    /// Updates the application list. Audio is captured only for applications
    /// that are muted or below full volume.
    func refresh(retryingFailures: Bool = false) {
        if retryingFailures { engine.allowRetry() }
        let previous = Dictionary(applications.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let updated = applicationProvider.applications()
            .map { info -> AudioApplication in
                let saved = info.bundleID.flatMap { savedLevels[$0] }
                return AudioApplication(
                    id: info.id,
                    name: info.name,
                    bundleID: info.bundleID,
                    volume: previous[info.id]?.volume ?? saved?.volume ?? 1,
                    isMuted: previous[info.id]?.isMuted ?? saved?.isMuted ?? false,
                    isAudioActive: info.isAudioActive
                )
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if applications != updated { applications = updated }

        engine.updateApplications(applications)
        updateObservation()
        publishMessage()
    }

    func setVolume(_ volume: Double, for applicationID: pid_t) {
        guard volume.isFinite, let index = applications.firstIndex(where: { $0.id == applicationID }) else { return }
        let clamped = Float(min(max(volume, 0), 1))
        applications[index].volume = clamped
        engine.setVolume(clamped, for: applicationID)
        levelChanged(applications[index])
    }

    func toggleMute(for applicationID: pid_t) {
        guard let index = applications.firstIndex(where: { $0.id == applicationID }) else { return }
        applications[index].isMuted.toggle()
        engine.setMuted(applications[index].isMuted, for: applicationID)
        levelChanged(applications[index])
    }

    /// Removes the private audio device before the process exits.
    func shutDown() {
        pendingRelease?.cancel()
        observer?.stop()
        isObserving = false
        engine.stop()
    }

    private func levelChanged(_ application: AudioApplication) {
        if let bundleID = application.bundleID {
            let level = AudioLevelStore.Level(volume: application.volume, isMuted: application.isMuted)
            savedLevels[bundleID] = level.isDefault ? nil : level
            store?.save(savedLevels)
        }
        pendingRelease?.cancel()
        if application.isAdjusted {
            updateObservation()
        } else {
            // The engine keeps the tap while a slider crosses 100%. Release it
            // even if the panel closes, and keep observing devices until then.
            pendingRelease = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                self?.refresh()
            }
        }
        publishMessage()
    }

    private func updateObservation() {
        let needsObservation = !savedLevels.isEmpty || applications.contains { $0.isAdjusted }
        guard needsObservation != isObserving else { return }
        isObserving = needsObservation
        if needsObservation { observer?.start() } else { observer?.stop() }
    }

    private func publishMessage() {
        if message != engine.message { message = engine.message }
    }
}

/// Matches an audio process with the application a user would recognize.
/// Browsers render audio in helper processes that do not share a bundle prefix.
enum AudioProcessOwnership {
    struct Candidate {
        let id: pid_t
        let bundleID: String?
    }

    static func owner(pid: pid_t, bundleID: String?, responsiblePID: pid_t?, candidates: [Candidate]) -> pid_t? {
        if candidates.contains(where: { $0.id == pid }) { return pid }
        if let responsiblePID, candidates.contains(where: { $0.id == responsiblePID }) { return responsiblePID }
        guard let bundleID, !bundleID.isEmpty else { return nil }
        if let exact = candidates.first(where: { $0.bundleID == bundleID }) { return exact.id }
        return candidates
            .filter { candidate in candidate.bundleID.map { bundleID.hasPrefix($0 + ".") } == true }
            .max { ($0.bundleID?.count ?? 0) < ($1.bundleID?.count ?? 0) }?
            .id
    }

    /// WebKit's audio process belongs to whichever application hosts the page.
    /// The symbol is private, so a missing one falls back to bundle matching.
    static func responsiblePID(for pid: pid_t) -> pid_t? {
        typealias Lookup = @convention(c) (pid_t) -> pid_t
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else {
            return nil
        }
        let result = unsafeBitCast(symbol, to: Lookup.self)(pid)
        return result > 0 ? result : nil
    }

    fileprivate static func owner(of process: CoreAudioProcessInfo, candidates: [Candidate]) -> pid_t? {
        owner(pid: process.pid, bundleID: process.bundleID,
              responsiblePID: responsiblePID(for: process.pid), candidates: candidates)
    }
}

@MainActor
final class SystemAudioApplicationProvider: AudioApplicationProviding {
    func applications() -> [AudioApplicationInfo] {
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier > 0
                && $0.bundleIdentifier != Bundle.main.bundleIdentifier
        }
        let candidates = running.map { AudioProcessOwnership.Candidate(id: $0.processIdentifier, bundleID: $0.bundleIdentifier) }
        let playing = Set(CoreAudioProcessInspector.processes().filter(\.isRunningOutput).compactMap {
            AudioProcessOwnership.owner(of: $0, candidates: candidates)
        })
        return running.map { application in
            AudioApplicationInfo(
                id: application.processIdentifier,
                name: application.localizedName ?? application.bundleIdentifier ?? String(localized: "Unknown application"),
                bundleID: application.bundleIdentifier,
                isAudioActive: playing.contains(application.processIdentifier)
            )
        }
    }
}

@MainActor
final class CoreAudioTopologyObserver: AudioTopologyObserving {
    var onChange: (() -> Void)?

    private struct Registration {
        let object: AudioObjectID
        let selector: AudioObjectPropertySelector
        // Core Audio removes a listener by block identity, so keep the block itself.
        let block: AudioObjectPropertyListenerBlock
    }

    private var systemListeners: [Registration] = []
    private var processListeners: [AudioObjectID: Registration] = [:]
    private var pendingChange: Task<Void, Never>?

    func start() {
        guard systemListeners.isEmpty else { return }
        let system = AudioObjectID(kAudioObjectSystemObject)
        systemListeners = [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyProcessObjectList]
            .compactMap { listen(to: system, selector: $0) }
        observeProcesses()
    }

    func stop() {
        pendingChange?.cancel()
        pendingChange = nil
        for registration in systemListeners + Array(processListeners.values) { remove(registration) }
        systemListeners = []
        processListeners = [:]
    }

    isolated deinit { stop() }

    private func observeProcesses() {
        let current = Set(CoreAudioProcessInspector.processes().map(\.objectID))
        for (id, registration) in processListeners where !current.contains(id) {
            remove(registration)
            processListeners[id] = nil
        }
        for id in current where processListeners[id] == nil {
            processListeners[id] = listen(to: id, selector: kAudioProcessPropertyIsRunningOutput)
        }
    }

    private func listen(to object: AudioObjectID, selector: AudioObjectPropertySelector) -> Registration? {
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.scheduleChange() }
        }
        var address = CoreAudioProcessInspector.propertyAddress(selector: selector)
        guard AudioObjectAddPropertyListenerBlock(object, &address, .main, block) == noErr else { return nil }
        return Registration(object: object, selector: selector, block: block)
    }

    private func remove(_ registration: Registration) {
        var address = CoreAudioProcessInspector.propertyAddress(selector: registration.selector)
        AudioObjectRemovePropertyListenerBlock(registration.object, &address, .main, registration.block)
    }

    /// Switching devices posts several notifications; handle them once.
    private func scheduleChange() {
        pendingChange?.cancel()
        pendingChange = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            guard let self else { return }
            self.observeProcesses()
            self.onChange?()
        }
    }
}

/// Mixing runs on the realtime audio thread: no allocation, locks, or actor hops.
enum AudioMixdown {
    /// Adds interleaved samples to the first two output channels, or averages
    /// them for a mono output, whatever buffer layout the device uses.
    static func add(_ input: AudioBuffer, gain: Float, to outputs: UnsafeMutableAudioBufferListPointer) {
        let inputChannels = Int(input.mNumberChannels)
        guard gain != 0, inputChannels > 0, let source = input.mData?.assumingMemoryBound(to: Float.self) else { return }
        let inputFrames = Int(input.mDataByteSize) / MemoryLayout<Float>.size / inputChannels
        let right = inputChannels > 1 ? 1 : 0

        var channelCount = 0
        for buffer in outputs { channelCount += Int(buffer.mNumberChannels) }

        var firstChannel = 0
        for buffer in outputs {
            let channels = Int(buffer.mNumberChannels)
            defer { firstChannel += channels }
            guard firstChannel < 2, channels > 0,
                  let target = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let frames = min(inputFrames, Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / channels)
            if channelCount == 1 {
                for frame in 0..<frames {
                    let start = frame * inputChannels
                    target[frame] += (source[start] + source[start + right]) * 0.5 * gain
                }
                continue
            }
            for channel in 0..<min(channels, 2 - firstChannel) {
                let offset = firstChannel + channel == 0 ? 0 : right
                for frame in 0..<frames {
                    target[frame * channels + channel] += source[frame * inputChannels + offset] * gain
                }
            }
        }
    }

    static func clear(_ outputs: UnsafeMutableAudioBufferListPointer) {
        for buffer in outputs {
            if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
        }
    }

    /// Several full-scale applications can add up beyond the valid range.
    static func limit(_ outputs: UnsafeMutableAudioBufferListPointer) {
        for buffer in outputs {
            guard let samples = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            for index in 0..<Int(buffer.mDataByteSize) / MemoryLayout<Float>.size {
                samples[index] = max(-1, min(1, samples[index]))
            }
        }
    }
}

@MainActor
final class CoreAudioProcessMixer: AudioProcessMixingProviding {
    private static let maxTaps = 96
    private static let aggregateUID = "com.macgiver.app-mixer.aggregate"

    // These buffers are the only state accessed by the realtime IO callback.
    // Main-thread mutations are single Float/Int32 writes and do not allocate.
    private let gains = UnsafeMutablePointer<Float>.allocate(capacity: CoreAudioProcessMixer.maxTaps)
    private let tapCount = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
    private let inputOffset = UnsafeMutablePointer<Int32>.allocate(capacity: 1)

    private var applications: [AudioApplication] = []
    private var slotOwners: [pid_t] = []
    // Includes targets that failed, so one failure is not retried on every refresh.
    private var attemptedObjects: Set<AudioObjectID> = []
    private var tapIDs: [AudioObjectID] = []
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?
    private var outputDeviceID = AudioObjectID(kAudioObjectUnknown)

    // A device that has just been connected may need a moment to accept a mixer.
    private static let retryDelays: [Duration] = [.seconds(1), .seconds(3)]
    private var setupFailed = false
    private var retryCount = 0
    private var retryTask: Task<Void, Never>?

    private(set) var message: String?

    init() {
        gains.initialize(repeating: 1, count: Self.maxTaps)
        tapCount.initialize(to: 0)
        inputOffset.initialize(to: 0)
    }

    isolated deinit {
        retryTask?.cancel()
        teardownAggregate()
        gains.deallocate()
        tapCount.deallocate()
        inputOffset.deallocate()
    }

    func stop() {
        retryTask?.cancel()
        setupFailed = false
        retryCount = 0
        teardownAggregate()
        attemptedObjects = []
        outputDeviceID = AudioObjectID(kAudioObjectUnknown)
        message = nil
    }

    func updateApplications(_ applications: [AudioApplication]) {
        self.applications = applications
        reconcile()
    }

    func allowRetry() {
        guard setupFailed else { return }
        attemptedObjects = []
        retryCount = 0
    }

    func setVolume(_ volume: Float, for applicationID: pid_t) {
        change(applicationID) { $0.volume = volume }
    }

    func setMuted(_ muted: Bool, for applicationID: pid_t) {
        change(applicationID) { $0.isMuted = muted }
    }

    private func change(_ applicationID: pid_t, _ update: (inout AudioApplication) -> Void) {
        guard let index = applications.firstIndex(where: { $0.id == applicationID }) else { return }
        update(&applications[index])
        if slotOwners.contains(applicationID) {
            // Keep the tap while a slider crosses 100%; the next refresh releases it.
            updateRealtimeGains()
        } else if applications[index].isAdjusted {
            reconcile()
        }
    }

    private func reconcile() {
        let adjusted = Set(applications.filter(\.isAdjusted).map(\.id))
        guard !adjusted.isEmpty else {
            if !attemptedObjects.isEmpty || aggregateID != kAudioObjectUnknown { stop() }
            message = nil
            return
        }

        let output = CoreAudioProcessInspector.defaultOutputDevice()
        guard output != kAudioObjectUnknown else {
            stop()
            message = String(localized: "No audio output is available.")
            return
        }

        let candidates = applications.map { AudioProcessOwnership.Candidate(id: $0.id, bundleID: $0.bundleID) }
        let targets = CoreAudioProcessInspector.processes().compactMap { process -> TapTarget? in
            guard process.isRunningOutput,
                  let owner = AudioProcessOwnership.owner(of: process, candidates: candidates),
                  adjusted.contains(owner) else { return nil }
            return TapTarget(processObject: process.objectID, owner: owner)
        }
        let objects = Set(targets.map(\.processObject))
        guard outputDeviceID != output || objects != attemptedObjects else {
            updateRealtimeGains()
            return
        }
        outputDeviceID = output
        attemptedObjects = objects
        retryCount = 0
        rebuild(targets)
    }

    private func rebuild(_ targets: [TapTarget]) {
        retryTask?.cancel()
        setupFailed = false
        rebuildAggregate(targets: targets)
        guard setupFailed, retryCount < Self.retryDelays.count else { return }
        let delay = Self.retryDelays[retryCount]
        retryCount += 1
        retryTask = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            self?.rebuild(targets)
        }
    }

    private func rebuildAggregate(targets: [TapTarget]) {
        teardownAggregate()
        message = nil
        guard !targets.isEmpty else { return }
        guard let outputUID = CoreAudioProcessInspector.deviceUID(outputDeviceID) else {
            setupFailed = true
            message = String(localized: "No audio output is available.")
            return
        }

        var tapUIDs: [String] = []
        for target in targets.prefix(Self.maxTaps) {
            let description = CATapDescription(stereoMixdownOfProcesses: [target.processObject])
            description.name = "MacGiver-\(target.owner)-\(target.processObject)"
            description.isPrivate = true
            description.muteBehavior = .mutedWhenTapped

            var tapID = AudioObjectID(kAudioObjectUnknown)
            let status = AudioHardwareCreateProcessTap(description, &tapID)
            guard status == noErr, tapID != kAudioObjectUnknown else {
                setupFailed = true
                message = String(localized: "Allow System Audio Recording for MacGiver, then refresh the mixer.")
                NSLog("[MacGiver] Could not create audio process tap: %d", status)
                continue
            }
            tapIDs.append(tapID)
            guard let tapUID = CoreAudioProcessInspector.tapUID(tapID) else {
                AudioHardwareDestroyProcessTap(tapIDs.removeLast())
                continue
            }
            tapUIDs.append(tapUID)
            slotOwners.append(target.owner)
        }
        guard !tapIDs.isEmpty else { return }
        tapCount.pointee = Int32(tapIDs.count)
        updateRealtimeGains()

        let aggregateDescription: [String: Any] = [
            kAudioAggregateDeviceNameKey: "MacGiver App Mixer",
            kAudioAggregateDeviceUIDKey: Self.aggregateUID,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: tapUIDs.map {
                [kAudioSubTapUIDKey: $0, kAudioSubTapDriftCompensationKey: true]
            }
        ]

        guard succeeded("create the aggregate", AudioHardwareCreateAggregateDevice(aggregateDescription as CFDictionary, &aggregateID)) else { return }

        let inputAddress = CoreAudioProcessInspector.propertyAddress(
            selector: kAudioDevicePropertyStreamConfiguration,
            scope: kAudioObjectPropertyScopeInput
        )
        // A device with microphones lists its own input buffers before the taps.
        inputOffset.pointee = Int32(max(0, CoreAudioProcessInspector.bufferCount(aggregateID, address: inputAddress) - tapIDs.count))

        guard succeeded("create the IO proc", AudioDeviceCreateIOProcIDWithBlock(&ioProcID, aggregateID, nil, makeIOBlock())) else { return }
        _ = succeeded("start IO", AudioDeviceStart(aggregateID, ioProcID))
    }

    /// A partial setup would leave tapped applications silent, so undo it.
    private func succeeded(_ step: String, _ status: OSStatus) -> Bool {
        guard status != noErr else { return true }
        NSLog("[MacGiver] App mixer could not %@: %d", step, status)
        teardownAggregate()
        setupFailed = true
        message = String(localized: "Could not start the app volume mixer. Check System Audio Recording permission.")
        return false
    }

    private func teardownAggregate() {
        if aggregateID != kAudioObjectUnknown {
            if let ioProcID {
                AudioDeviceStop(aggregateID, ioProcID)
                AudioDeviceDestroyIOProcID(aggregateID, ioProcID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        ioProcID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        for tapID in tapIDs { AudioHardwareDestroyProcessTap(tapID) }
        tapIDs = []
        tapCount.pointee = 0
        slotOwners = []
    }

    private func updateRealtimeGains() {
        let levels = Dictionary(applications.map { ($0.id, $0.isMuted ? 0 : $0.volume) }, uniquingKeysWith: { first, _ in first })
        for (slot, owner) in slotOwners.enumerated() { gains[slot] = levels[owner] ?? 1 }
    }

    private func makeIOBlock() -> AudioDeviceIOBlock {
        let gains = self.gains
        let tapCount = self.tapCount
        let inputOffset = self.inputOffset

        return { _, inputData, _, outputData, _ in
            let outputs = UnsafeMutableAudioBufferListPointer(outputData)
            let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inputData))
            AudioMixdown.clear(outputs)
            let offset = Int(inputOffset.pointee)
            for slot in 0..<Int(tapCount.pointee) where offset + slot < inputs.count {
                AudioMixdown.add(inputs[offset + slot], gain: gains[slot], to: outputs)
            }
            AudioMixdown.limit(outputs)
        }
    }

    private struct TapTarget {
        let processObject: AudioObjectID
        let owner: pid_t
    }
}

fileprivate struct CoreAudioProcessInfo {
    let objectID: AudioObjectID
    let pid: pid_t
    let bundleID: String?
    let isRunningOutput: Bool
}

private enum CoreAudioProcessInspector {
    static func processes() -> [CoreAudioProcessInfo] {
        propertyArray(
            objectID: AudioObjectID(kAudioObjectSystemObject),
            address: propertyAddress(selector: kAudioHardwarePropertyProcessObjectList),
            type: AudioObjectID.self
        ).compactMap { objectID in
            let pid = scalar(
                objectID: objectID,
                address: propertyAddress(selector: kAudioProcessPropertyPID),
                fallback: pid_t(-1)
            )
            guard pid > 0 else { return nil }
            return CoreAudioProcessInfo(
                objectID: objectID,
                pid: pid,
                bundleID: string(objectID: objectID, address: propertyAddress(selector: kAudioProcessPropertyBundleID)),
                isRunningOutput: scalar(
                    objectID: objectID,
                    address: propertyAddress(selector: kAudioProcessPropertyIsRunningOutput),
                    fallback: UInt32(0)
                ) != 0
            )
        }
    }

    static func defaultOutputDevice() -> AudioObjectID {
        scalar(
            objectID: AudioObjectID(kAudioObjectSystemObject),
            address: propertyAddress(selector: kAudioHardwarePropertyDefaultOutputDevice),
            fallback: AudioObjectID(kAudioObjectUnknown)
        )
    }

    static func deviceUID(_ objectID: AudioObjectID) -> String? {
        string(
            objectID: objectID,
            address: propertyAddress(selector: kAudioDevicePropertyDeviceUID)
        )
    }

    static func tapUID(_ objectID: AudioObjectID) -> String? {
        string(objectID: objectID, address: propertyAddress(selector: kAudioTapPropertyUID))
    }

    static func propertyAddress(
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    static func bufferCount(_ objectID: AudioObjectID, address: AudioObjectPropertyAddress) -> Int {
        var address = address
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(objectID, &address, 0, nil, &size) == noErr,
              size > 0 else {
            return 0
        }

        let raw = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, raw) == noErr else {
            return 0
        }
        return Int(raw.assumingMemoryBound(to: AudioBufferList.self).pointee.mNumberBuffers)
    }

    private static func scalar<T>(
        objectID: AudioObjectID,
        address: AudioObjectPropertyAddress,
        fallback: T
    ) -> T {
        var address = address
        var value = fallback
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, pointer)
        }
        return status == noErr ? value : fallback
    }

    private static func propertyArray<T>(
        objectID: AudioObjectID,
        address: AudioObjectPropertyAddress,
        type: T.Type
    ) -> [T] {
        var address = address
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(objectID, &address, 0, nil, &size) == noErr,
              size > 0 else {
            return []
        }

        let count = Int(size) / MemoryLayout<T>.stride
        let raw = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size),
            alignment: MemoryLayout<T>.alignment
        )
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, raw) == noErr else {
            return []
        }
        return Array(
            UnsafeBufferPointer(
                start: raw.bindMemory(to: T.self, capacity: count),
                count: count
            )
        )
    }

    private static func string(objectID: AudioObjectID, address: AudioObjectPropertyAddress) -> String? {
        var address = address
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, pointer)
        }
        guard status == noErr, let value else { return nil }
        // These properties follow the Core Audio copy rule: the caller releases them.
        return value.takeRetainedValue() as String
    }
}

enum SystemOutputVolume {
    static func read() -> Double? {
        guard let (device, property) = currentControl() else { return nil }
        var address = property
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr,
              (0...1).contains(value) else { return nil }
        return Double(value)
    }

    static func write(_ level: Double) -> Bool {
        guard let (device, property) = currentControl() else { return false }
        var address = property
        var value = Float32(level)
        let size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectSetPropertyData(device, &address, 0, nil, size, &value) == noErr
    }

    private static func currentControl() -> (AudioObjectID, AudioObjectPropertyAddress)? {
        let device = CoreAudioProcessInspector.defaultOutputDevice()
        guard device != kAudioObjectUnknown else { return nil }

        // Prefer the virtual main control so changing level preserves channel balance.
        let selectors = [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyVolumeScalar]
        for selector in selectors {
            var address = CoreAudioProcessInspector.propertyAddress(selector: selector, scope: kAudioDevicePropertyScopeOutput)
            var settable = DarwinBoolean(false)
            if AudioObjectIsPropertySettable(device, &address, &settable) == noErr, settable.boolValue {
                return (device, address)
            }
        }
        return nil
    }
}
