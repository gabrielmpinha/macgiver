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
    let menuBarRouter = PanelRouter()
    private let audioMixer = AudioMixer(observer: CoreAudioTopologyObserver(), store: AudioLevelStore(defaults: .standard))
    private let batteryMonitor = BatteryMonitor()
    private let storageMonitor = StorageMonitor()
    private let homebrewManager = HomebrewManager()
    private let releaseChecker = GitHubReleaseChecker()
    private let loginItem = LoginItem()
    private lazy var alerts = SystemAlerts(batteryMonitor: batteryMonitor, storageMonitor: storageMonitor,
                                           delivery: UserNotificationAlerts())
    private let defaults = UserDefaults.standard

    @Published private(set) var menuBarInserted = true
    @Published private(set) var placement = AppPlacement.preferred(in: .standard)
    @Published private(set) var hasNotch = NotchLayout.current != nil

    /// Lets Shortcuts reach the running app's models.
    private(set) static weak var shared: AppPresentation?

    weak var menuBarWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var notchPanel: NotchPanel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.shared = self
        // XCTest hosts the app; keep it from contacting GitHub or the notification center.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            _ = alerts
            releaseChecker.scheduleAutomaticChecks()
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(updatePlacement),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(collapseNotch),
            name: NSWorkspace.activeSpaceDidChangeNotification, object: nil
        )
        appState.onWillBeginTextExtraction = { [weak self] in
            self?.collapseNotch()
            self?.closeMenuBarWindow()
        }
        updatePlacement()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard homebrewManager.isModifyingPackages else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = String(localized: "Homebrew is still working")
        alert.informativeText = String(localized: "Quitting now can leave a package half installed.")
        alert.addButton(withTitle: String(localized: "Keep Working"))
        alert.addButton(withTitle: String(localized: "Stop and Quit"))
        NSApp.activate()
        guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        homebrewManager.cancelCurrentOperation()
        Task {
            // Homebrew cleans up after an interrupt; do not wait forever for it.
            for _ in 0..<50 where homebrewManager.isModifyingPackages { try? await Task.sleep(for: .milliseconds(200)) }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        appState.shutDown()
        audioMixer.shutDown()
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
            .environmentObject(releaseChecker)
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
                .environmentObject(batteryMonitor)
                .environmentObject(appState))
        }
        let router = PanelRouter()
        panel.handleEscape = { router.goBack() }
        panel.makeDashboard = { [weak self, weak panel] layout in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(withUtilities(MenuBarView(
                router: router,
                notchLayout: layout,
                playback: panel?.playback,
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
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        for pane in SettingsPane.allCases {
            let content = SettingsContent(presentation: self, pane: pane)
                .environmentObject(appState)
                .environmentObject(loginItem)
                .environmentObject(alerts)
                .environmentObject(releaseChecker)
            let controller = NSHostingController(rootView: content)
            controller.sizingOptions = .preferredContentSize
            controller.title = pane.title
            let item = NSTabViewItem(viewController: controller)
            item.label = pane.title
            item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: nil)
            tabs.addTabViewItem(item)
        }
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        return window
    }

    func windowWillClose(_ notification: Notification) {
        settingsWindow = nil
    }
}

private struct SettingsContent: View {
    @ObservedObject var presentation: AppPresentation
    let pane: SettingsPane

    var body: some View {
        switch pane {
        case .general:
            GeneralSettings(
                placement: Binding(get: { presentation.placement }, set: { presentation.setPlacement($0) }),
                hasNotch: presentation.hasNotch
            )
        case .shortcuts: ShortcutSettings()
        case .permissions: PermissionSettings()
        }
    }
}
