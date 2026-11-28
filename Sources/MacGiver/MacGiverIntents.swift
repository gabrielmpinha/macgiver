import AppIntents

enum MacGiverIntentCommand: Equatable, Sendable {
    case refresh
    case beginTextExtraction
    case setKeepAwake(Bool)
}

@MainActor
final class MacGiverIntentBridge {
    static let shared = MacGiverIntentBridge()

    private var handler: (@MainActor (MacGiverIntentCommand) -> Void)?

    func register(handler: @escaping @MainActor (MacGiverIntentCommand) -> Void) {
        self.handler = handler
    }

    func unregister() {
        handler = nil
    }

    func send(_ command: MacGiverIntentCommand) {
        handler?(command)
    }
}

struct RefreshMacGiverIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh MacGiver"
    static let description = IntentDescription("Refresh MacGiver's hardware status.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            MacGiverIntentBridge.shared.send(.refresh)
        }
        return .result()
    }
}

struct StartTextExtractorIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Text Extractor"
    static let description = IntentDescription("Capture text from the screen.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            MacGiverIntentBridge.shared.send(.beginTextExtraction)
        }
        return .result()
    }
}

struct EnableKeepAwakeIntent: AppIntent {
    static let title: LocalizedStringResource = "Enable Keep Awake"
    static let description = IntentDescription("Keep the Mac awake.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            MacGiverIntentBridge.shared.send(.setKeepAwake(true))
        }
        return .result()
    }
}

struct DisableKeepAwakeIntent: AppIntent {
    static let title: LocalizedStringResource = "Disable Keep Awake"
    static let description = IntentDescription("Allow the Mac to sleep normally.")
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            MacGiverIntentBridge.shared.send(.setKeepAwake(false))
        }
        return .result()
    }
}
