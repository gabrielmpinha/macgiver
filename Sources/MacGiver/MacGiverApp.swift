import AppKit
import SwiftUI

@main
struct MacGiverApp: App {
    @StateObject private var appState: AppState
    @StateObject private var batteryMonitor: BatteryMonitor
    @StateObject private var storageMonitor: StorageMonitor
    @StateObject private var notificationCoordinator: SystemNotificationCoordinator
    @StateObject private var permissionCenter: PermissionCenter
    @StateObject private var clipboardController: ClipboardHistoryController
    @StateObject private var audioMixer: AudioMixer
    @StateObject private var homebrewManager: HomebrewManager

    init() {
        let appState = AppState(registerGlobalShortcut: true)
        let batteryMonitor = BatteryMonitor()
        let storageMonitor = StorageMonitor()
        let audioMixer = AudioMixer()
        _batteryMonitor = StateObject(wrappedValue: batteryMonitor)
        _storageMonitor = StateObject(wrappedValue: storageMonitor)
        _appState = StateObject(wrappedValue: appState)
        _permissionCenter = StateObject(wrappedValue: PermissionCenter())
        _clipboardController = StateObject(wrappedValue: ClipboardHistoryController())
        _audioMixer = StateObject(wrappedValue: audioMixer)
        _homebrewManager = StateObject(wrappedValue: HomebrewManager())
        _notificationCoordinator = StateObject(wrappedValue: SystemNotificationCoordinator(
            batteryMonitor: batteryMonitor,
            storageMonitor: storageMonitor
        ))

        MacGiverIntentBridge.shared.register { command in
            switch command {
            case .refresh:
                appState.refreshKeyboardLight()
                if audioMixer.isActive {
                    audioMixer.refresh()
                }
            case .beginTextExtraction:
                appState.beginTextExtraction()
            case .setKeepAwake(let enabled):
                if appState.keepAwakeEnabled != enabled {
                    appState.toggleKeepAwake()
                }
            }
        }
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environmentObject(appState)
                .environmentObject(batteryMonitor)
                .environmentObject(storageMonitor)
                .environmentObject(audioMixer)
                .environmentObject(homebrewManager)
                .environmentObject(clipboardController)
        } label: {
            Image(systemName: appState.menuBarSymbolName)
                .symbolRenderingMode(.hierarchical)
                .help("MacGiver")
        }
        .menuBarExtraStyle(.window)
        .environmentObject(appState)
        .environmentObject(audioMixer)
        .commands {
            MacGiverCommands(appState: appState, audioMixer: audioMixer)
        }

        Settings {
            SettingsView()
                .environmentObject(appState)
                .environmentObject(notificationCoordinator)
                .environmentObject(permissionCenter)
        }
    }
}

private struct MacGiverCommands: Commands {
    let appState: AppState
    let audioMixer: AudioMixer
    @Environment(\.openSettings) private var openSettings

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

        // The Settings scene normally supplies this item. Replacing the group
        // keeps one canonical Settings… command with the standard shortcut.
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
