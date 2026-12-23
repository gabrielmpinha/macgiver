import AppKit
import Combine
import Foundation
import IOKit.pwr_mgt

@MainActor
final class AppState: ObservableObject {
    @Published private(set) var keepAwakeEnabled = false
    /// Nil while Keep Awake has no time limit.
    @Published private(set) var keepAwakeEndDate: Date?
    @Published private(set) var keepAwakeMessage: String?
    @Published var keepsDisplayAwake: Bool {
        didSet {
            guard keepsDisplayAwake != oldValue else { return }
            shortcutDefaults.set(keepsDisplayAwake, forKey: Self.keepsDisplayAwakeKey)
            if keepAwakeEnabled { startKeepAwake(until: keepAwakeEndDate) }
        }
    }
    @Published private(set) var keyboardLockEnabled = false
    @Published private(set) var keyboardLockMessage: String?
    @Published private(set) var keyboardLockNeedsPermission = false
    @Published private(set) var keyboardLightSupported = true
    @Published private(set) var keyboardLightEnabled: Bool?
    @Published private(set) var keyboardLightChanging = false
    @Published private(set) var keyboardLightMessage: String?
    @Published private(set) var textExtractorShortcut: TextExtractorShortcut
    @Published private(set) var textExtractorShortcutMessage: String?

    var onWillBeginTextExtraction: (() -> Void)?

    private let sleepPreventer = SleepPreventer()
    private let keyboardBlocker = KeyboardBlocker()
    private let textExtractor = TextExtractorController()
    private let keyboardBacklightController: KeyboardBacklightController
    private let shortcutDefaults: UserDefaults
    private var keepAwakeTimer: Task<Void, Never>?
    private static let keepsDisplayAwakeKey = "keepAwake.includesDisplay"
    private var globalShortcut: GlobalShortcutRegistrar?
    private static let keyboardLightReadError = String(localized: "Could not read the built-in keyboard backlight. Try again.")

    init(
        keyboardBacklightController: KeyboardBacklightController = KeyboardBacklightController(),
        registerGlobalShortcut: Bool = false,
        shortcutDefaults: UserDefaults = .standard
    ) {
        self.keyboardBacklightController = keyboardBacklightController
        self.shortcutDefaults = shortcutDefaults
        self.textExtractorShortcut = TextExtractorShortcut.load(from: shortcutDefaults)
        keepsDisplayAwake = shortcutDefaults.bool(forKey: Self.keepsDisplayAwakeKey)
        refreshKeyboardLight()
        keyboardBlocker.onStop = { [weak self] reason in self?.keyboardBlockerStopped(reason) }

        guard registerGlobalShortcut else { return }

        let registrar = GlobalShortcutRegistrar { [weak self] in
            self?.beginTextExtraction()
        }
        globalShortcut = registrar
        if !registrar.register(textExtractorShortcut) {
            textExtractorShortcutMessage = String(localized: "That shortcut is already in use. Choose another one.")
        }
    }

    enum Status { case idle, awake, locked }

    var status: Status {
        keyboardLockEnabled ? .locked : keepAwakeEnabled ? .awake : .idle
    }

    func toggleKeepAwake() {
        if keepAwakeEnabled { stopKeepAwake() } else { startKeepAwake(until: nil) }
    }

    func keepAwake(for duration: TimeInterval?) {
        startKeepAwake(until: duration.map { Date().addingTimeInterval($0) })
    }

    func stopKeepAwake() {
        keepAwakeTimer?.cancel()
        keepAwakeTimer = nil
        sleepPreventer.stop()
        keepAwakeEnabled = false
        keepAwakeEndDate = nil
        keepAwakeMessage = nil
    }

    private func startKeepAwake(until endDate: Date?) {
        guard sleepPreventer.start(includingDisplay: keepsDisplayAwake) else {
            stopKeepAwake()
            keepAwakeMessage = String(localized: "macOS did not allow MacGiver to keep the Mac awake. Try again.")
            return
        }
        keepAwakeMessage = nil
        keepAwakeEnabled = true
        keepAwakeEndDate = endDate
        keepAwakeTimer?.cancel()
        keepAwakeTimer = endDate.map { endDate in
            Task { [weak self] in
                do { try await Task.sleep(for: .seconds(max(0, endDate.timeIntervalSinceNow))) } catch { return }
                self?.stopKeepAwake()
            }
        }
    }

    func toggleKeyboardLock() {
        if keyboardLockEnabled {
            keyboardBlocker.stop()
            keyboardLockEnabled = false
            clearKeyboardLockMessage()
            return
        }

        switch keyboardBlocker.start() {
        case .started:
            keyboardLockEnabled = true
            clearKeyboardLockMessage()
        case .accessibilityRequired:
            keyboardLockNeedsPermission = true
            keyboardLockMessage = String(localized: "Lock Keyboard needs Accessibility access.")
        case .failed:
            keyboardLockNeedsPermission = false
            keyboardLockMessage = String(localized: "Could not lock the keyboard. Please try again.")
        }
    }

    private func clearKeyboardLockMessage() {
        keyboardLockNeedsPermission = false
        keyboardLockMessage = nil
    }

    private func keyboardBlockerStopped(_ reason: KeyboardBlocker.StopReason) {
        keyboardLockEnabled = false
        clearKeyboardLockMessage()
        if reason == .accessLost {
            keyboardLockNeedsPermission = true
            keyboardLockMessage = String(localized: "The keyboard was unlocked because MacGiver lost Accessibility access.")
        }
    }

    /// Leaves neither a sleep assertion nor a keyboard lock behind.
    func shutDown() {
        stopKeepAwake()
        if keyboardLockEnabled { toggleKeyboardLock() }
    }

    /// Drops a permission message once the user has granted access.
    func refreshPermissionMessages() {
        if keyboardLockNeedsPermission, AXIsProcessTrusted() { clearKeyboardLockMessage() }
    }

    func beginTextExtraction() {
        onWillBeginTextExtraction?()
        textExtractor.begin()
    }

    @discardableResult
    func setTextExtractorShortcut(_ shortcut: TextExtractorShortcut) -> Bool {
        guard shortcut.isValid else {
            textExtractorShortcutMessage = String(localized: "Use at least one Command, Control, or Option modifier.")
            return false
        }

        if let globalShortcut, !globalShortcut.register(shortcut) {
            textExtractorShortcutMessage = String(localized: "That shortcut is already in use. Choose another one.")
            return false
        }

        shortcut.save(to: shortcutDefaults)
        textExtractorShortcut = shortcut
        textExtractorShortcutMessage = nil
        return true
    }

    func resetTextExtractorShortcut() {
        _ = setTextExtractorShortcut(.defaultValue)
    }

    func refreshKeyboardLight() {
        guard !keyboardLightChanging else { return }
        let enabled = keyboardBacklightController.brightness().map { $0 > 0 }
        // Polled while a panel is open, so publish only real changes.
        if keyboardLightEnabled != enabled { keyboardLightEnabled = enabled }
        let supported = enabled != nil || keyboardBacklightController.isSupported
        if keyboardLightSupported != supported { keyboardLightSupported = supported }
        guard supported else {
            if keyboardLightMessage != nil { keyboardLightMessage = nil }
            return
        }
        if enabled == nil {
            if keyboardLightMessage != Self.keyboardLightReadError { keyboardLightMessage = Self.keyboardLightReadError }
        } else if keyboardLightMessage == Self.keyboardLightReadError {
            keyboardLightMessage = nil
        }
    }

    func retryKeyboardLight() {
        keyboardLightMessage = nil
        refreshKeyboardLight()
    }

    func setKeyboardLightEnabled(_ enabled: Bool) async {
        guard !keyboardLightChanging else { return }
        keyboardLightChanging = true
        let result = await keyboardBacklightController.setEnabled(enabled)
        keyboardLightChanging = false
        keyboardLightMessage = nil
        // Also reread on failure: a rejected or unconfirmed write may still have
        // changed the hardware. Unknown is distinct from off.
        refreshKeyboardLight()

        switch result {
        case .succeeded:
            break
        case .unavailable:
            keyboardLightMessage = Self.keyboardLightReadError
        case .failed:
            keyboardLightMessage = String(localized: "Could not confirm the keyboard brightness change. Try again.")
        }
    }
}

private final class SleepPreventer {
    private var assertionID: IOPMAssertionID = 0

    func start(includingDisplay: Bool) -> Bool {
        let type = includingDisplay ? kIOPMAssertionTypePreventUserIdleDisplaySleep : kIOPMAssertionTypePreventUserIdleSystemSleep
        var newAssertion: IOPMAssertionID = 0
        guard IOPMAssertionCreateWithName(
            type as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "MacGiver: keep the Mac awake" as CFString,
            &newAssertion
        ) == kIOReturnSuccess else { return false }
        // Replace the previous assertion only after the new one is active.
        stop()
        assertionID = newAssertion
        return true
    }

    func stop() {
        guard assertionID != 0 else { return }
        IOPMAssertionRelease(assertionID)
        assertionID = 0
    }

    deinit {
        stop()
    }
}

/// Recognizes the emergency exit: both Command keys held together.
struct KeyboardUnlockGesture {
    static let holdDuration: Duration = .seconds(3)
    // Device-dependent flags from IOLLEvent.h distinguish the two keys.
    private static let bothCommands: UInt64 = 0x08 | 0x10

    static func isHeld(_ flags: CGEventFlags) -> Bool {
        flags.rawValue & bothCommands == bothCommands
    }
}

@MainActor
final class KeyboardBlocker {
    enum StartResult {
        case started
        case accessibilityRequired
        case failed
    }

    enum StopReason { case gesture, accessLost }

    /// Marks media keys sent by MacGiver's own playback buttons.
    static let ownEventMarker: Int64 = 0x4D47_4B52

    var onStop: ((StopReason) -> Void)?
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var unlockTask: Task<Void, Never>?

    func start() -> StartResult {
        guard eventTap == nil else { return .started }

        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else {
            return .accessibilityRequired
        }

        // System-defined events carry the volume, brightness, and media keys.
        let events: [UInt32] = [CGEventType.keyDown.rawValue, CGEventType.keyUp.rawValue,
                                CGEventType.flagsChanged.rawValue, UInt32(NSEvent.EventType.systemDefined.rawValue)]
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: events.reduce(0) { $0 | (CGEventMask(1) << CGEventMask($1)) },
            callback: keyboardEventCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ), let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            return .failed
        }

        eventTap = tap
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return .started
    }

    func stop() {
        unlockTask?.cancel()
        unlockTask = nil
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
            CFMachPortInvalidate(eventTap)
        }
        runLoopSource = nil
        eventTap = nil
    }

    /// Returns whether the event should be discarded.
    func blocks(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let eventTap, AXIsProcessTrusted() {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            } else {
                stop()
                onStop?(.accessLost)
            }
            return false
        case .flagsChanged:
            updateUnlockGesture(isHeld: KeyboardUnlockGesture.isHeld(event.flags))
            return true
        case .keyDown, .keyUp:
            return true
        default:
            // Subtype 8 is a media key. Others include mouse button state.
            return NSEvent(cgEvent: event)?.subtype.rawValue == 8
                && event.getIntegerValueField(.eventSourceUserData) != Self.ownEventMarker
        }
    }

    private func updateUnlockGesture(isHeld: Bool) {
        guard isHeld else {
            unlockTask?.cancel()
            unlockTask = nil
            return
        }
        guard unlockTask == nil else { return }
        unlockTask = Task { [weak self] in
            do { try await Task.sleep(for: KeyboardUnlockGesture.holdDuration) } catch { return }
            self?.stop()
            self?.onStop?(.gesture)
        }
    }

    isolated deinit {
        stop()
    }
}

private func keyboardEventCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let blocker = Unmanaged<KeyboardBlocker>.fromOpaque(userInfo).takeUnretainedValue()
    // The tap's run-loop source is installed on the main run loop.
    nonisolated(unsafe) let received = event
    let isBlocked = MainActor.assumeIsolated { blocker.blocks(type, received) }
    return isBlocked ? nil : Unmanaged.passUnretained(event)
}
