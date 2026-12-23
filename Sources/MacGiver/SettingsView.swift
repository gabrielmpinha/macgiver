import SwiftUI

enum SettingsPane: CaseIterable {
    case general, shortcuts, permissions

    var title: String {
        switch self {
        case .general: String(localized: "General")
        case .shortcuts: String(localized: "Shortcuts")
        case .permissions: String(localized: "Permissions")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .shortcuts: "keyboard"
        case .permissions: "hand.raised"
        }
    }
}

private extension View {
    func settingsPane() -> some View {
        formStyle(.grouped)
            .scrollDisabled(true)
            .frame(width: 520)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct GeneralSettings: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var loginItem: LoginItem
    @EnvironmentObject private var alerts: SystemAlerts
    @EnvironmentObject private var releaseChecker: GitHubReleaseChecker
    @Binding var placement: AppPlacement
    let hasNotch: Bool

    var body: some View {
        Form {
            Section {
                Toggle("Open MacGiver at login", isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.setEnabled($0) }))
                if loginItem.needsApproval {
                    LabeledContent("Allow MacGiver in Login Items to finish.") {
                        Button("Open System Settings", action: loginItem.openSettings)
                    }
                }
                if let message = loginItem.message { Text(message).foregroundStyle(.secondary) }

                Picker("Show MacGiver in", selection: $placement) {
                    Text("Menu Bar").tag(AppPlacement.menuBar)
                    Text("Notch").tag(AppPlacement.notch)
                }
                .disabled(!hasNotch && placement != .notch)
                if !hasNotch {
                    Text("Notch mode uses the menu bar when a display with a camera notch is unavailable.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Toggle("Keep the display on too", isOn: $appState.keepsDisplayAwake)
            } header: {
                Text("Keep Awake")
            }

            Section {
                Toggle(isOn: Binding(get: { alerts.isEnabled }, set: { enabled in Task { await alerts.setEnabled(enabled) } })) {
                    Text("Alert me about low battery and storage")
                    Text("At 20% battery, or when the startup disk is 90% full.")
                }
                if alerts.isDenied {
                    LabeledContent("Notifications are turned off for MacGiver.") {
                        Button("Open System Settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                        }
                    }
                }
            } header: {
                Text("Alerts")
            }

            Section {
                Toggle(isOn: $releaseChecker.checksAutomatically) {
                    Text("Check for updates automatically")
                    Text("Asks GitHub for the latest release once a day.")
                }
                LabeledContent("Version", value: AppMetadata.version)
            } header: {
                Text("Updates")
            }
        }
        .settingsPane()
        .onAppear(perform: loginItem.refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in loginItem.refresh() }
    }
}

struct ShortcutSettings: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    ShortcutRecorderView(shortcut: appState.textExtractorShortcut) { shortcut in
                        _ = appState.setTextExtractorShortcut(shortcut)
                    }
                    .frame(width: 150, height: 26)
                } label: {
                    Text("Extract Text")
                    Text("Starts from any app.")
                }
                if let message = appState.textExtractorShortcutMessage {
                    Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.secondary)
                }
                LabeledContent("Default: \(TextExtractorShortcut.defaultValue.displayString)") {
                    Button("Reset to Default", action: appState.resetTextExtractorShortcut)
                        .disabled(appState.textExtractorShortcut == .defaultValue)
                }
            }
        }
        .settingsPane()
    }
}

struct PermissionSettings: View {
    /// Bumped when the user may be back from System Settings.
    @State private var refreshCount = 0

    var body: some View {
        Form {
            Section {
                ForEach(MacPermission.allCases) { permission in
                    LabeledContent {
                        HStack(spacing: 10) {
                            status(permission.isGranted).fixedSize()
                            Button("Open", action: permission.openSettings)
                                .accessibilityLabel(Text("Open System Settings"))
                        }
                    } label: {
                        Label {
                            Text(permission.title)
                            Text(permission.reason)
                        } icon: {
                            Image(systemName: permission.symbol).frame(width: 22)
                        }
                    }
                }
                .id(refreshCount)
            } footer: {
                Text("macOS asks for each permission the first time you use the feature that needs it.")
                    .foregroundStyle(.secondary)
            }
        }
        .settingsPane()
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refreshCount += 1 }
    }

    private func status(_ isGranted: Bool?) -> some View {
        Group {
            switch isGranted {
            case true?: Label("Allowed", systemImage: "checkmark.circle.fill")
            case false?: Text("Not allowed")
            case nil: Text("Checked when used")
            }
        }
        .foregroundStyle(.secondary)
    }
}
