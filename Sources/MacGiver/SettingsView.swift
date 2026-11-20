import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        Form {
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

            Section("Notifications") {
                Toggle("Critical system alerts", isOn: Binding(
                    get: { notificationCoordinator.notificationsEnabled },
                    set: { enabled in
                        if enabled {
                            Task { await notificationCoordinator.requestAuthorization() }
                        } else {
                            notificationCoordinator.disableNotifications()
                        }
                    }
                ))
                .disabled(notificationCoordinator.authorizationStatus == .denied)

                Text("Notifications are delivered even when the panel is closed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if !notificationCoordinator.notificationsEnabled {
                    Button("Allow Notifications") {
                        Task { await notificationCoordinator.requestAuthorization() }
                    }
                    .disabled(notificationCoordinator.authorizationStatus == .denied)
                }

                Text(notificationCoordinator.statusDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let errorMessage = notificationCoordinator.errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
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
        .frame(width: 580, height: 430)
    }

    @EnvironmentObject private var notificationCoordinator: SystemNotificationCoordinator
}
