import AppKit
import SwiftUI

@MainActor
final class PanelRouter: ObservableObject {
    enum Page { case battery, storage, volume, homebrew, updates }

    @Published private(set) var page: Page?
    @Published var search = ""

    func open(_ page: Page) { self.page = page }

    func reset() {
        page = nil
        search = ""
    }

    /// One level at a time: clear a search, then leave the page.
    /// Returns false at the overview, where Escape closes the panel.
    @discardableResult
    func goBack() -> Bool {
        if !search.isEmpty {
            search = ""
            return true
        }
        guard page != nil else { return false }
        page = nil
        return true
    }
}

/// The one panel behind both the menu bar item and the notch.
struct MenuBarView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var audioMixer: AudioMixer
    @EnvironmentObject private var battery: BatteryMonitor
    @EnvironmentObject private var storage: StorageMonitor
    @EnvironmentObject private var releaseChecker: GitHubReleaseChecker
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var router: PanelRouter
    var notchLayout: NotchLayout?
    var playback: NotchPlayback?
    var onOpenSettings: () -> Void = {}
    var onClose: (() -> Void)?
    @State private var availableHeight: CGFloat = 700
    @State private var openingScreenID: NSNumber?

    var body: some View {
        Group {
            if let notchLayout {
                let shoulder = NotchDashboardShape.shoulderHeight
                VStack(spacing: 0) {
                    notchHeader
                    page(maxHeight: notchLayout.expandedMaxHeight - shoulder - 42)
                }
                .padding(.top, shoulder)
                .frame(width: notchLayout.expandedWidth)
                .background {
                    NotchPanelMaterial(shape: NotchDashboardShape(connectionWidth: notchLayout.previewWidth))
                }
                .preferredColorScheme(.dark)
                .environment(\.colorScheme, .dark)
            } else {
                page(maxHeight: availableHeight)
                    .frame(width: Metrics.panelWidth)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            if notchLayout == nil { updateAvailableHeight(isOpening: true) }
            battery.setDetailedSampling(true)
            storage.setDetailedSampling(true)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            if notchLayout == nil { updateAvailableHeight() }
        }
        .task {
            if notchLayout != nil, !reduceMotion {
                // Keep the first hardware refresh off the opening frames.
                do { try await Task.sleep(for: .seconds(NotchFrameTransition.dashboardOpeningDuration)) } catch { return }
            }
            while !Task.isCancelled {
                appState.refreshKeyboardLight()
                appState.refreshPermissionMessages()
                audioMixer.refresh()
                do { try await Task.sleep(for: .seconds(2)) } catch { break }
            }
        }
        .onDisappear {
            router.reset()
            battery.setDetailedSampling(false)
            storage.setDetailedSampling(false)
        }
    }

    private func page(maxHeight: CGFloat) -> some View {
        PanelScrollView(maxHeight: maxHeight) {
            Group {
                switch router.page {
                case .battery: BatteryMenuPanel(onBack: goBack)
                case .storage: StorageMenuPanel(onBack: goBack)
                case .volume: VolumeMenuPanel(onBack: goBack)
                case .homebrew: HomebrewMenuPanel(router: router, onBack: goBack)
                case .updates: GitHubUpdatesPanel(checker: releaseChecker, onBack: goBack)
                case nil: overview
                }
            }
            // The leaving page disappears at once, so the panel never measures two pages.
            .transition(.asymmetric(
                insertion: reduceMotion ? .opacity : .offset(x: router.page == nil ? -20 : 20).combined(with: .opacity),
                removal: .identity
            ))
            .padding(notchLayout == nil ? Metrics.padding : 16)
        }
        .id(router.page)
        .background {
            if router.page != nil && notchLayout == nil {
                Button("Back") { navigate { router.goBack() } }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
        }
    }

    private func open(_ page: PanelRouter.Page) { navigate { router.open(page) } }

    private func goBack() {
        navigate {
            router.search = ""
            router.goBack()
        }
    }

    private func navigate(_ change: () -> Void) {
        withAnimation(.snappy(duration: reduceMotion ? 0.12 : 0.22), change)
    }

    // MARK: Overview

    private var overview: some View {
        VStack(alignment: .leading, spacing: Metrics.padding) {
            if notchLayout == nil { header }
            if appState.keyboardLockEnabled { lockBanner }
            if let playback {
                NowPlayingView(playback: playback)
                    .padding(12)
                    .background { TileBackground() }
            }
            controls
            messages
            status
            tools
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            PaperclipM()
                .stroke(style: StrokeStyle(lineWidth: PaperclipM.lineWidth(for: 20), lineCap: .round))
                .frame(width: 20, height: 20)
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text("MacGiver")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            updateButton
            moreMenu
        }
        .padding(.leading, 4)
    }

    private var notchHeader: some View {
        HStack(spacing: 8) {
            Text("MacGiver")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            updateButton
            moreMenu
            IconButton(title: "Collapse MacGiver", symbol: "chevron.up") { onClose?() }
        }
        .padding(.horizontal, 20)
        .frame(height: 42)
    }

    @ViewBuilder
    private var updateButton: some View {
        if releaseChecker.updateAvailable {
            Button("Update available") { open(.updates) }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
        }
    }

    private var moreMenu: some View {
        Menu {
            Button("Check for updates") { open(.updates) }
            Button("Settings…", action: onOpenSettings).keyboardShortcut(",", modifiers: .command)
            Divider()
            Button("About MacGiver", action: AppMetadata.showAbout)
            Button("MacGiver Help", action: AppMetadata.openHelp)
            Divider()
            Button("Quit MacGiver") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q", modifiers: .command)
        } label: {
            Label("More", systemImage: "ellipsis").labelStyle(.iconOnly).frame(width: 28, height: 28)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(TileButtonStyle())
        .fixedSize()
    }

    private var lockBanner: some View {
        Notice(message: String(localized: "The keyboard is locked. Click Unlock, or hold both Command keys for 3 seconds."),
               symbol: "lock.fill") {
            Button("Unlock", action: appState.toggleKeyboardLock).buttonStyle(.borderedProminent)
        }
    }

    private var controls: some View {
        Grid(horizontalSpacing: Metrics.spacing, verticalSpacing: Metrics.spacing) {
            GridRow {
                keepAwake
                tile("Lock Keyboard", hint: "Blocks keyboard input while enabled. Use the mouse or trackpad to turn it off.",
                     symbol: appState.keyboardLockEnabled ? "lock.fill" : "keyboard", isOn: appState.keyboardLockEnabled) {
                    _ in appState.toggleKeyboardLock()
                }
            }
            GridRow {
                tile("Keyboard Light", hint: "Turns the built-in keyboard backlight on or off.",
                     symbol: "light.max", isOn: appState.keyboardLightEnabled == true,
                     state: appState.keyboardLightEnabled == nil ? String(localized: "Unavailable") : nil) { enabled in
                    Task { await appState.setKeyboardLightEnabled(enabled) }
                }
                .disabled(appState.keyboardLightEnabled == nil || appState.keyboardLightChanging)
                Button(action: appState.beginTextExtraction) {
                    ControlTile(title: "Extract Text", state: appState.textExtractorShortcut.displayString, symbol: "text.viewfinder")
                }
                .buttonStyle(TileButtonStyle())
                .help("Select text from anywhere")
            }
        }
    }

    private var keepAwake: some View {
        tile("Keep Awake", hint: "Prevents the Mac from going to sleep while enabled.",
             symbol: "cup.and.saucer.fill", isOn: appState.keepAwakeEnabled,
             state: appState.keepAwakeEndDate.map {
                 String(localized: "Until \($0.formatted(date: .omitted, time: .shortened))", comment: "Keep Awake end time.")
             }) { _ in appState.toggleKeepAwake() }
            .overlay(alignment: .topTrailing) {
                Menu {
                    Button("30 minutes") { appState.keepAwake(for: 30 * 60) }
                    Button("1 hour") { appState.keepAwake(for: 60 * 60) }
                    Button("2 hours") { appState.keepAwake(for: 2 * 60 * 60) }
                    Button("Until turned off") { appState.keepAwake(for: nil) }
                    Divider()
                    Toggle("Keep the display on too", isOn: $appState.keepsDisplayAwake)
                } label: {
                    Image(systemName: "timer").font(.caption).padding(6).contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .foregroundStyle(.secondary)
                .fixedSize()
                .help("Keep Awake duration")
                .accessibilityLabel("Keep Awake duration")
            }
    }

    private func tile(_ title: LocalizedStringKey, hint: LocalizedStringKey, symbol: String, isOn: Bool,
                      state: String? = nil, set: @escaping @MainActor @Sendable (Bool) -> Void) -> some View {
        Toggle(title, isOn: Binding(get: { isOn }, set: { set($0) }))
            .toggleStyle(ControlTileToggleStyle(
                title: title, state: state ?? (isOn ? String(localized: "On") : String(localized: "Off")), symbol: symbol
            ))
            .help(Text(hint))
            .accessibilityHint(Text(hint))
    }

    @ViewBuilder
    private var messages: some View {
        if let message = appState.keepAwakeMessage { Notice(message: message) }
        if let message = appState.keyboardLockMessage {
            Notice(message: message) {
                if appState.keyboardLockNeedsPermission {
                    Button("Open System Settings") { MacPermission.accessibility.openSettings() }
                }
            }
        }
        if let message = appState.keyboardLightMessage {
            Notice(message: message) {
                Button("Retry Keyboard Light", action: appState.retryKeyboardLight)
            }
        }
    }

    private var status: some View {
        Grid(horizontalSpacing: Metrics.spacing) {
            GridRow {
                BatteryTile { open(.battery) }
                StorageTile { open(.storage) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var tools: some View {
        PanelSection {
            ToolRow(title: "App volume", detail: audioMixer.applicationSummary, symbol: "slider.horizontal.3") { open(.volume) }
            RowDivider(inset: 42)
            HomebrewRow { open(.homebrew) }
        }
    }

    private func updateAvailableHeight(isOpening: Bool = false) {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        let openingScreen = NSScreen.screens.first {
            openingScreenID != nil && $0.deviceDescription[key] as? NSNumber == openingScreenID
        }
        let pointerScreen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
        let screen = isOpening ? (pointerScreen ?? NSScreen.main) : (openingScreen ?? NSScreen.main)
        openingScreenID = screen?.deviceDescription[key] as? NSNumber
        availableHeight = min(700, max(1, (screen?.visibleFrame.height ?? 724) - 24))
    }
}

private struct StatusTile: View {
    let title: LocalizedStringKey
    let symbol: String
    let value: String
    let detail: String
    let percent: Double?
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: symbol).foregroundStyle(tint)
                    Text(title).foregroundStyle(.secondary)
                }
                .font(.subheadline.weight(.medium))
                Text(value)
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 2)
                if let percent { CapacityBar(percent: percent, tint: tint) }
            }
            .multilineTextAlignment(.leading)
            .padding(11)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(verbatim: "\(value), \(detail)"))
        .accessibilityHint("Shows details")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, action)
    }
}

private struct BatteryTile: View {
    @EnvironmentObject private var monitor: BatteryMonitor
    let action: () -> Void

    var body: some View {
        let reading = monitor.reading
        let isAvailable = reading.availability == .available
        StatusTile(title: "Battery", symbol: reading.symbolName, value: reading.percentText,
                   detail: isAvailable ? reading.timeDetail ?? reading.state.localizedTitle : reading.unavailableTitle,
                   percent: reading.percent, tint: isAvailable ? reading.tint : .secondary, action: action)
    }
}

private struct StorageTile: View {
    @EnvironmentObject private var monitor: StorageMonitor
    let action: () -> Void

    var body: some View {
        let reading = monitor.reading
        StatusTile(title: "Storage", symbol: "internaldrive.fill", value: reading.freeText,
                   detail: reading.usedPercent == nil
                       ? String(localized: "Storage unavailable")
                       : String(localized: "available · \(reading.usedPercentText) used", comment: "Below the free disk space."),
                   percent: reading.usedPercent, tint: reading.tint, action: action)
    }
}

private struct ToolRow: View {
    let title: LocalizedStringKey
    let detail: String
    let symbol: String
    var badge: Int = 0
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.body.weight(.medium)).foregroundStyle(.tint).frame(width: 20)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.callout.weight(.medium))
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                if badge > 0 {
                    Text(badge.formatted())
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(.primary.opacity(0.12), in: Capsule())
                        .accessibilityHidden(true)
                }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 46)
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityElement(children: .combine)
    }
}

private struct HomebrewRow: View {
    @EnvironmentObject private var manager: HomebrewManager
    let action: () -> Void

    var body: some View {
        ToolRow(title: "Homebrew", detail: detail, symbol: "shippingbox", badge: manager.outdatedCount, action: action)
    }

    private var detail: String {
        if !manager.isAvailable { return String(localized: "Homebrew not found") }
        if let progress = manager.batchProgressMessage { return progress }
        if !manager.isLoaded {
            return manager.isRefreshing ? String(localized: "Loading packages…") : String(localized: "Open to load packages")
        }
        return String(localized: "\(manager.packages.count.formatted()) installed · \(manager.outdatedCount.formatted()) updates")
    }
}
