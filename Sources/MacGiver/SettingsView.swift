import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @Binding var placement: AppPlacement
    let hasNotch: Bool

    var body: some View {
        Form {
            Section("Placement") {
                Picker("Show MacGiver in", selection: $placement) {
                    Text("Menu Bar").tag(AppPlacement.menuBar)
                    Text("Notch").tag(AppPlacement.notch)
                        .disabled(!hasNotch && placement != .notch)
                }

                if !hasNotch {
                    Text("Notch mode uses the menu bar when a display with a camera notch is unavailable.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Text Extractor") {
                HStack {
                    Label("Text Extractor Shortcut", systemImage: "keyboard")
                    Spacer(minLength: 20)
                    ShortcutRecorderView(shortcut: appState.textExtractorShortcut) { shortcut in
                        _ = appState.setTextExtractorShortcut(shortcut)
                    }
                    .frame(width: 150, height: 26)
                }

                Text("Choose a shortcut to start Text Extractor from anywhere.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let message = appState.textExtractorShortcutMessage {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                HStack {
                    Text("The default shortcut is Command-Shift-7.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Reset to Default") {
                        appState.resetTextExtractorShortcut()
                    }
                    .disabled(appState.textExtractorShortcut != .defaultValue)
                }
            }

            Section {
                Label("Screen Recording permission is required for selection.", systemImage: "record.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding(20)
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
    }
}
