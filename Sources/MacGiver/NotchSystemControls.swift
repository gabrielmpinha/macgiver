import CoreGraphics
import Darwin
import Foundation
import Observation

@MainActor
@Observable
final class NotchSystemControls {
    var isDashboardOpen = false
    private(set) var volume: Double?
    private(set) var brightness: Double?
    private let display = BuiltinDisplayBrightness()

    func refresh(displayID: CGDirectDisplayID?) {
        let volume = SystemOutputVolume.read()
        let brightness = display.read(displayID)
        if self.volume != volume { self.volume = volume }
        if self.brightness != brightness { self.brightness = brightness }
    }

    func setVolume(_ level: Double) {
        guard level.isFinite else { return }
        let level = Self.roundedLevel(level)
        guard volume != level else { return }
        volume = SystemOutputVolume.write(level) ? level : SystemOutputVolume.read()
    }

    func setBrightness(_ level: Double, displayID: CGDirectDisplayID?) {
        guard level.isFinite else { return }
        let level = Self.roundedLevel(level)
        guard brightness != level else { return }
        brightness = display.write(level, to: displayID) ? level : display.read(displayID)
    }

    private static func roundedLevel(_ level: Double) -> Double {
        (min(1, max(0, level)) * 100).rounded() / 100
    }
}

/// DisplayServices is loaded at runtime so the notch remains available if macOS
/// changes the private built-in display controls.
@MainActor
private struct BuiltinDisplayBrightness {
    private typealias Read = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Write = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias Notify = @convention(c) (CGDirectDisplayID, Double) -> Void

    // Keep the library loaded for the lifetime of its resolved function pointers.
    private static let library = dlopen(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
        RTLD_LAZY | RTLD_LOCAL
    )

    private let get: Read?
    private let set: Write?
    private let notify: Notify?

    init() {
        let library = Self.library
        get = library.flatMap { dlsym($0, "DisplayServicesGetBrightness") }
            .map { unsafeBitCast($0, to: Read.self) }
        set = library.flatMap { dlsym($0, "DisplayServicesSetBrightness") }
            .map { unsafeBitCast($0, to: Write.self) }
        notify = library.flatMap { dlsym($0, "DisplayServicesBrightnessChanged") }
            .map { unsafeBitCast($0, to: Notify.self) }
    }

    func read(_ displayID: CGDirectDisplayID?) -> Double? {
        guard let displayID, CGDisplayIsBuiltin(displayID) != 0, let get, set != nil else { return nil }
        var value: Float = 0
        guard get(displayID, &value) == 0, (0...1).contains(value) else { return nil }
        return Double(value)
    }

    func write(_ level: Double, to displayID: CGDirectDisplayID?) -> Bool {
        guard let displayID, CGDisplayIsBuiltin(displayID) != 0,
              let set, set(displayID, Float(level)) == 0 else { return false }
        notify?(displayID, level)
        return true
    }
}
