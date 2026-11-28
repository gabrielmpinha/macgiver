import AppKit
import SwiftUI

enum AppPlacement: String {
    case menuBar
    case notch

    static let defaultsKey = "appPlacement"

    static func preferred(in defaults: UserDefaults) -> Self {
        defaults.string(forKey: defaultsKey).flatMap(Self.init(rawValue:)) ?? .menuBar
    }

    func resolved(hasNotch: Bool) -> Self {
        self == .notch && hasNotch ? .notch : .menuBar
    }
}

@MainActor
final class AppPresentation: NSObject, NSApplicationDelegate, NSWindowDelegate, ObservableObject {
    let appState = AppState(registerGlobalShortcut: true)
    let audioMixer = AudioMixer()
    private let batteryMonitor = BatteryMonitor()
    private let storageMonitor = StorageMonitor()
    private let homebrewManager = HomebrewManager()
    private let defaults = UserDefaults.standard

    @Published private(set) var menuBarInserted = true
    @Published private(set) var placement = AppPlacement.preferred(in: .standard)
    @Published private(set) var hasNotch = NotchLayout.current != nil

    weak var menuBarWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var notchPanel: NotchPanel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationCenter.default.addObserver(
            self, selector: #selector(updatePlacement),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(collapseNotch),
            name: NSWorkspace.activeSpaceDidChangeNotification, object: nil
        )
        appState.onWillBeginTextExtraction = { [weak self] in self?.collapseNotch() }
        updatePlacement()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if let notchPanel {
            notchPanel.expand()
        } else {
            // Also provides a way back if macOS lets the user remove the menu extra.
            setMenuBarInserted(true)
            openSettings()
        }
        return false
    }

    func withUtilities<Content: View>(_ content: Content) -> some View {
        content
            .environmentObject(appState)
            .environmentObject(batteryMonitor)
            .environmentObject(storageMonitor)
            .environmentObject(audioMixer)
            .environmentObject(homebrewManager)
    }

    func menuBarInsertionChanged(_ isInserted: Bool) {
        guard menuBarInserted != isInserted, notchPanel == nil else { return }
        // SwiftUI can write its insertion binding while evaluating the scene.
        Task { @MainActor [weak self] in
            guard let self, self.notchPanel == nil else { return }
            self.setMenuBarInserted(isInserted)
        }
    }

    private func setMenuBarInserted(_ isInserted: Bool) {
        guard menuBarInserted != isInserted else { return }
        menuBarInserted = isInserted
    }

    func setPlacement(_ placement: AppPlacement) {
        guard placement != self.placement else { return }
        defaults.set(placement.rawValue, forKey: AppPlacement.defaultsKey)
        self.placement = placement
        updatePlacement()
    }

    @objc private func updatePlacement() {
        let layout = NotchLayout.current
        if hasNotch != (layout != nil) { hasNotch = layout != nil }
        if let layout, placement.resolved(hasNotch: hasNotch) == .notch {
            let panel = notchPanel ?? makeNotchPanel()
            notchPanel = panel
            panel.present(at: layout)
            closeMenuBarWindow()
            setMenuBarInserted(false)
        } else {
            notchPanel?.dismiss()
            notchPanel = nil
            setMenuBarInserted(true)
        }
    }

    @objc private func collapseNotch() {
        notchPanel?.collapse(animated: false)
    }

    private func makeNotchPanel() -> NotchPanel {
        let panel = NotchPanel()
        panel.makeLauncher = { [weak self, weak panel] layout in
            guard let self, let panel else { return AnyView(EmptyView()) }
            return AnyView(NotchLauncher(
                layout: layout, controls: panel.controls, playback: panel.playback,
                onToggle: { [weak panel] in panel?.toggleDashboard() }
            )
                .environmentObject(batteryMonitor))
        }
        panel.makeDashboard = { [weak self, weak panel] layout in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(withUtilities(MenuBarView(
                notchLayout: layout,
                onOpenSettings: { [weak self] in self?.openSettings() },
                onClose: { [weak panel] in panel?.collapse() }
            )))
        }
        return panel
    }

    private func closeMenuBarWindow() {
        if let menuBarWindow, menuBarWindow.isVisible {
            menuBarWindow.close()
        }
    }

    func openSettings() {
        closeMenuBarWindow()
        notchPanel?.collapse(animated: false)
        let window = settingsWindow ?? makeSettingsWindow()
        settingsWindow = window
        NSApp.activate()
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeSettingsWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: .zero,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: true
        )
        window.title = String(localized: "Settings")
        window.isReleasedWhenClosed = false
        window.delegate = self
        let hosting = NSHostingView(rootView: PlacementSettingsContent(presentation: self).environmentObject(appState))
        window.contentView = hosting
        window.setContentSize(hosting.fittingSize)
        window.center()
        return window
    }

    func windowWillClose(_ notification: Notification) {
        settingsWindow = nil
    }
}

private struct PlacementSettingsContent: View {
    @ObservedObject var presentation: AppPresentation

    var body: some View {
        SettingsView(
            placement: Binding(get: { presentation.placement }, set: presentation.setPlacement),
            hasNotch: presentation.hasNotch
        )
    }
}
