import AppKit
import SwiftUI

@main
struct MacGiverApp: App {
    @NSApplicationDelegateAdaptor(AppPresentation.self) private var presentation

    var body: some Scene {
        MacGiverMenu(presentation: presentation, appState: presentation.appState)
    }
}

private struct MacGiverMenu: Scene {
    @ObservedObject var presentation: AppPresentation
    @ObservedObject var appState: AppState

    var body: some Scene {
        MenuBarExtra(isInserted: Binding(
            get: { presentation.menuBarInserted },
            set: { presentation.menuBarInsertionChanged($0) }
        )) {
            presentation.withUtilities(MenuBarView(
                router: presentation.menuBarRouter, onOpenSettings: presentation.openSettings
            ))
                .background(MenuBarWindowReader { presentation.menuBarWindow = $0 })
        } label: {
            Group {
                switch appState.status {
                case .idle: Image(nsImage: PaperclipM.menuBarImage)
                case .awake: Image(systemName: "cup.and.saucer.fill")
                case .locked: Image(systemName: "lock.fill")
                }
            }
            .accessibilityLabel("MacGiver")
            .help("MacGiver")
        }
        .menuBarExtraStyle(.window)
        .commands {
            MacGiverCommands(appState: appState, openSettings: presentation.openSettings)
        }
    }
}

private struct MenuBarWindowReader: NSViewRepresentable {
    let onMove: (NSWindow?) -> Void

    func makeNSView(context: Context) -> Reader {
        Reader(onMove: onMove)
    }

    func updateNSView(_ view: Reader, context: Context) {}

    final class Reader: NSView {
        let onMove: (NSWindow?) -> Void

        init(onMove: @escaping (NSWindow?) -> Void) {
            self.onMove = onMove
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onMove(window)
        }
    }
}

private struct MacGiverCommands: Commands {
    let appState: AppState
    let openSettings: () -> Void

    var body: some Commands {
        // Replace the system item so About is represented exactly once.
        CommandGroup(replacing: .appInfo) {
            Button("About MacGiver", action: AppMetadata.showAbout)
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…", action: openSettings)
                .keyboardShortcut(",", modifiers: .command)
        }
        CommandMenu("MacGiver") {
            // Its keyboard shortcut is global and configurable, so none is declared here.
            Button("Extract Text", action: appState.beginTextExtraction)
        }
        // Keep the system Help menu and add app-specific documentation without
        // claiming a shortcut that belongs to macOS Help search.
        CommandGroup(after: .help) {
            Button("MacGiver Help", action: AppMetadata.openHelp)
        }
    }
}
