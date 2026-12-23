import AppKit
import ApplicationServices
import CoreGraphics
import SwiftUI

enum MacPermission: String, CaseIterable, Identifiable {
    case accessibility
    case screenRecording
    case audioCapture
    case automation

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .accessibility: "Accessibility"
        case .screenRecording: "Screen Recording"
        case .audioCapture: "System Audio Recording"
        case .automation: "Automation"
        }
    }

    var reason: LocalizedStringKey {
        switch self {
        case .accessibility: "Lock Keyboard and the notch media keys"
        case .screenRecording: "Text Extractor"
        case .audioCapture: "App volume"
        case .automation: "Artwork and progress from Safari, Music, and Spotify"
        }
    }

    var symbol: String {
        switch self {
        case .accessibility: "accessibility"
        case .screenRecording: "rectangle.dashed.badge.record"
        case .audioCapture: "waveform"
        case .automation: "gearshape.2"
        }
    }

    var settingsURL: URL {
        let pane = switch self {
        case .accessibility: "Privacy_Accessibility"
        // System Audio Recording shares the Screen Recording page.
        case .screenRecording, .audioCapture: "Privacy_ScreenCapture"
        case .automation: "Privacy_Automation"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!
    }

    /// Nil when macOS offers no way to check without asking the user.
    /// These checks never show a permission prompt.
    var isGranted: Bool? {
        switch self {
        case .accessibility: AXIsProcessTrusted()
        case .screenRecording: CGPreflightScreenCaptureAccess()
        case .audioCapture, .automation: nil
        }
    }

    @MainActor
    func openSettings() {
        NSWorkspace.shared.open(settingsURL)
    }
}
