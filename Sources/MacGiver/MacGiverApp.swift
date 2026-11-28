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
            set: presentation.menuBarInsertionChanged
        )) {
            presentation.withUtilities(MenuBarView(onOpenSettings: presentation.openSettings))
                .background(MenuBarWindowReader { presentation.menuBarWindow = $0 })
        } label: {
            Image(systemName: appState.menuBarSymbolName)
                .symbolRenderingMode(.hierarchical)
                .help("MacGiver")
        }
        .menuBarExtraStyle(.window)
        .commands {
            MacGiverCommands(
                appState: appState,
                audioMixer: presentation.audioMixer,
                openSettings: presentation.openSettings
            )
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
    let audioMixer: AudioMixer
    let openSettings: () -> Void

    var body: some Commands {
        // Replace the system item so About is represented exactly once.
        CommandGroup(replacing: .appInfo) {
            Button("About MacGiver") {
                NSApplication.shared.orderFrontStandardAboutPanel(options: [
                    .applicationName: "MacGiver",
                    .applicationVersion: AppMetadata.version,
                    .credits: NSAttributedString(string: "Native macOS utilities by Gabriel Pinheiro")
                ])
            }
        }

        CommandGroup(replacing: .appSettings) {
            Button("Settings…") {
                openSettings()
            }
            .keyboardShortcut(",", modifiers: .command)
        }

        CommandMenu("MacGiver") {
            Button("Text Extractor") {
                appState.beginTextExtraction()
            }
            .keyboardShortcut("7", modifiers: [.command, .shift])

            Button("Refresh") {
                appState.refreshKeyboardLight()
                if audioMixer.isActive {
                    audioMixer.refresh()
                }
            }
            .keyboardShortcut("r", modifiers: .command)
        }

        // Keep the system Help menu and add app-specific documentation without
        // claiming a shortcut that belongs to macOS Help search.
        CommandGroup(after: .help) {
            Button("MacGiver Help") {
                guard let url = URL(string: "https://github.com/gabrielmpinha/macgiver#usage") else { return }
                NSWorkspace.shared.open(url)
            }
        }
    }
}
