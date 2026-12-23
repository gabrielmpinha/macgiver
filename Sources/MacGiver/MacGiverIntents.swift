import AppIntents
import Foundation

/// Shortcuts runs these inside MacGiver's own process, launching it if needed.
@MainActor
private func runningServices() throws -> AppPresentation {
    guard let presentation = AppPresentation.shared else { throw MacGiverIntentError.notReady }
    return presentation
}

enum MacGiverIntentError: Error, CustomLocalizedStringResourceConvertible {
    case notReady
    case failed(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notReady: "MacGiver is still starting. Try again."
        case .failed(let message): "\(message)"
        }
    }
}

struct KeepAwakeIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Keep Awake"
    static let description = IntentDescription("Prevents the Mac from going to sleep while enabled.")

    @Parameter(title: "On", default: true) var isOn: Bool
    @Parameter(title: "Minutes", description: "Leave empty for no time limit.", inclusiveRange: (1, 1440)) var minutes: Int?

    @MainActor
    func perform() async throws -> some IntentResult {
        let state = try runningServices().appState
        if isOn {
            state.keepAwake(for: minutes.map { Double($0) * 60 })
            if let message = state.keepAwakeMessage { throw MacGiverIntentError.failed(message) }
        } else {
            state.stopKeepAwake()
        }
        return .result()
    }
}

struct KeyboardLightIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Keyboard Light"
    static let description = IntentDescription("Turns the built-in keyboard backlight on or off.")

    @Parameter(title: "On", default: true) var isOn: Bool

    @MainActor
    func perform() async throws -> some IntentResult {
        let state = try runningServices().appState
        await state.setKeyboardLightEnabled(isOn)
        guard state.keyboardLightEnabled == isOn else {
            throw MacGiverIntentError.failed(state.keyboardLightMessage ?? String(localized: "Unavailable on this Mac"))
        }
        return .result()
    }
}

struct ExtractTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Extract Text from Screen"
    static let description = IntentDescription("Select an area of the screen to see its text and copy it.")

    @MainActor
    func perform() async throws -> some IntentResult {
        try runningServices().appState.beginTextExtraction()
        return .result()
    }
}

struct MacGiverShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: KeepAwakeIntent(), phrases: ["Keep my Mac awake with \(.applicationName)"],
                    shortTitle: "Keep Awake", systemImageName: "cup.and.saucer.fill")
        AppShortcut(intent: ExtractTextIntent(), phrases: ["Extract text with \(.applicationName)"],
                    shortTitle: "Extract Text", systemImageName: "text.viewfinder")
    }
}
