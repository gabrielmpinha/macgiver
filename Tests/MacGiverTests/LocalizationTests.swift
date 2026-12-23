import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import MacGiver

final class LocalizationTests: XCTestCase {
    private var appBundle: Bundle { Bundle(for: AppState.self) }

    func testEveryLanguageHasCompleteCompiledResources() throws {
        XCTAssertEqual(appBundle.developmentLocalization, "en")
        XCTAssertTrue(Set(["en", "pt", "es"]).isSubset(of: Set(appBundle.localizations)))

        // Read the actual compiled tables instead of localizedString, whose
        // English fallback can hide missing translations.
        for ext in ["strings", "stringsdict"] {
            let english = try table(language: "en", extension: ext)
            XCTAssertFalse(english.isEmpty)
            for language in ["pt", "es"] {
                let translated = try table(language: language, extension: ext)
                XCTAssertEqual(Set(translated.keys), Set(english.keys), "Incomplete \(language).\(ext)")
            }
        }
        XCTAssertGreaterThan(try table(language: "en", extension: "strings").count, 60)
    }

    func testRecentAppCopyExistsInEveryLanguage() throws {
        let requiredKeys: Set<String> = [
            "About MacGiver", "Settings…", "Refresh", "MacGiver Help",
            "Show MacGiver in", "Menu Bar", "Notch", "Open MacGiver", "Collapse MacGiver",
            "System Volume", "Screen Brightness", "Now Playing", "Media source", "Playback position",
            "Previous Track", "Play or Pause", "Next Track",
            "Notch mode uses the menu bar when a display with a camera notch is unavailable.",
            "Prevents the Mac from going to sleep while enabled.",
            "Blocks keyboard input while enabled. Use the mouse or trackpad to turn it off.",
            "The keyboard is locked. Click Unlock, or hold both Command keys for 3 seconds.",
            "Turns the built-in keyboard backlight on or off.", "On", "Off",
            "Cancel Homebrew operation", "Homebrew operation cancelled", "Homebrew operation cancelled.",
            "Homebrew will update these packages:\n%@\n\nThis may take a few minutes.",
            "Accessibility", "Screen Recording", "System Audio Recording", "Automation",
            "Battery low", "Storage almost full", "Open System Settings"
        ]

        for language in ["en", "pt", "es"] {
            let localizedKeys = try table(language: language, extension: "strings").keys
            XCTAssertTrue(requiredKeys.isSubset(of: Set(localizedKeys)), "Missing recent copy in \(language)")
        }
    }

    func testNativeLanguageMatchingIncludesRegionalVariantsAndFallback() {
        let available = appBundle.localizations
        for (preferences, expected) in [
            (["pt-BR", "en"], "pt"), (["pt-PT", "en"], "pt"),
            (["es-MX", "en"], "es"), (["es-ES", "en"], "es"),
            (["en-GB", "pt"], "en"), (["fr", "es-MX", "en"], "es")
        ] {
            XCTAssertEqual(Bundle.preferredLocalizations(from: available, forPreferences: preferences).first, expected)
        }
    }

    /// Some xcodebuild invocations silently ignore -testLanguage, which would
    /// run every "language" in the same one.
    func testTheRequestedLanguageIsActive() throws {
        guard let requested = ProcessInfo.processInfo.environment["EXPECTED_LANGUAGE"] else {
            throw XCTSkip("Set TEST_RUNNER_EXPECTED_LANGUAGE to check the language")
        }
        XCTAssertEqual(appBundle.preferredLocalizations.first, requested)
    }

    func testModelStringsUseTheAppLanguage() throws {
        // Run this suite with xcodebuild -testLanguage en / pt / es. These are
        // fresh host launches, so both Foundation and SwiftUI use native selection.
        let language = try XCTUnwrap(appBundle.preferredLocalizations.first)
        let expected = try XCTUnwrap([
            "en": ["On battery", "Charging", "Fully charged", "Plugged in · not charging", "Status unavailable",
                   "Leaving the battery", "Entering the battery", "No battery power flow", "Reading unavailable",
                   "Until full", "Time remaining", "On external power", "Estimating…"],
            "pt": ["Usando a bateria", "Carregando", "Carga completa", "Conectado · sem carregar", "Estado indisponível",
                   "Saindo da bateria", "Entrando na bateria", "Sem fluxo de energia na bateria", "Leitura indisponível",
                   "Até completar", "Tempo restante", "Na alimentação externa", "Calculando…"],
            "es": ["Usando la batería", "Cargando", "Carga completa", "Conectado · sin cargar", "Estado no disponible",
                   "Saliendo de la batería", "Entrando en la batería", "Sin flujo de energía en la batería", "Lectura no disponible",
                   "Hasta completar", "Tiempo restante", "Con alimentación externa", "Calculando…"]
        ][language], "Unexpected app language: \(language)")

        let states: [BatteryReading.State] = [.discharging, .charging, .charged, .pluggedIn, .unknown]
        var actual = states.map(\.localizedTitle)
        actual += [6.9, -6.9, 0, nil].map { BatteryReading(watts: $0).flowText }
        actual += [BatteryReading(state: .charging).timeTitle, BatteryReading().timeTitle,
                   BatteryReading(state: .pluggedIn).timeText, BatteryReading().timeText]
        XCTAssertEqual(actual, expected)
        XCTAssertEqual(BatteryReading(state: .charged).timeText, expected[2])
        XCTAssertEqual(BatteryReading.State.discharging.rawValue, "On battery", "Identity must remain language-independent")
    }

    func testDurationBoundariesUseLocalizedUnits() throws {
        let language = try XCTUnwrap(appBundle.preferredLocalizations.first)
        let expected = language == "en" ? ["0m", "1m", "59m", "1h 0m", "1h 1m", "2h 11m"]
            : ["0 min", "1 min", "59 min", "1 h 0 min", "1 h 1 min", "2 h 11 min"]
        let actual = [0, 1, 59, 60, 61, 131].map { BatteryReading(minutesRemaining: $0).timeText }
        XCTAssertEqual(actual, expected)
    }

    func testPluralCountsInTheSelectedLanguage() throws {
        let language = try XCTUnwrap(appBundle.preferredLocalizations.first)
        let expected = try XCTUnwrap([
            "en": ["Starting update of 1 package…", "Starting update of 2 packages…"],
            "pt": ["Iniciando a atualização de 1 pacote…", "Iniciando a atualização de 2 pacotes…"],
            "es": ["Iniciando la actualización de 1 paquete…", "Iniciando la actualización de 2 paquetes…"]
        ][language])
        XCTAssertEqual([1, 2].map { String(localized: "Starting update of \($0) packages…", bundle: appBundle) }, expected)
    }

    func testRegionalNumberFormattingPreservesScaleAndDirection() {
        // POSIX gives a deterministic decimal point even when the user has
        // customized the separators for the current region in System Settings.
        for (identifier, decimal) in [("en_US_POSIX", "."), ("pt_BR", ","), ("es_ES", ",")] {
            let locale = Locale(identifier: identifier)
            XCTAssertEqual(BatteryReading.formatPower(6.9, locale: locale), "+6\(decimal)9 W")
            XCTAssertEqual(BatteryReading.formatPower(-6.9, locale: locale), "-6\(decimal)9 W")
            XCTAssertEqual(BatteryReading.formatPower(6.9, signed: false, locale: locale), "6\(decimal)9 W")
            for percent in [0.0, 50, 100] {
                let text = BatteryReading.formatPercent(percent, locale: locale)
                XCTAssertTrue(text.hasPrefix(String(Int(percent))), text)
                XCTAssertTrue(text.hasSuffix("%"), text)
            }
        }
        XCTAssertEqual(BatteryReading().percentText, "—")
        XCTAssertEqual(BatteryReading().signedPowerText, "—")
        XCTAssertEqual(BatteryReading(watts: -6.9).powerText, BatteryReading.formatPower(6.9, signed: false))
    }

    @MainActor
    func testBacklightErrorIsLocalizedAndClearsOnRecovery() throws {
        var brightness: Double?
        let state = AppState(keyboardBacklightController: KeyboardBacklightController(
            readBrightness: { brightness }, writeBrightness: { _ in false }
        ))
        let language = try XCTUnwrap(appBundle.preferredLocalizations.first)
        let expected = try XCTUnwrap([
            "en": "Could not read the built-in keyboard backlight. Try again.",
            "pt": "Não foi possível consultar a iluminação do teclado integrado. Tente novamente.",
            "es": "No se pudo consultar la iluminación del teclado integrado. Vuelve a intentarlo."
        ][language])
        XCTAssertEqual(state.keyboardLightMessage, expected)
        brightness = 0.4
        state.refreshKeyboardLight()
        XCTAssertNil(state.keyboardLightMessage)
    }

    @MainActor
    func testLocalizedPanelsRender() async throws {
        let models = PanelModels()
        models.battery.refreshBattery()
        models.storage.refreshStorage()
        let compact = models.inject(MenuBarView(router: PanelRouter()))
        try await attachPanel(compact.preferredColorScheme(.light), name: "compact", maximumHeight: 650)
        try await attachPanel(compact.preferredColorScheme(.dark), name: "compact-dark", maximumHeight: 650)

        let pages: [(PanelRouter.Page, String)] = [
            (.battery, "battery"), (.storage, "storage"), (.volume, "volume"), (.homebrew, "homebrew"), (.updates, "updates")
        ]
        for (page, name) in pages {
            let router = PanelRouter()
            router.open(page)
            try await attachPanel(models.inject(MenuBarView(router: router)).preferredColorScheme(.light), name: name, maximumHeight: 700)
        }

        let layout = try XCTUnwrap(NotchLayout(
            frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 45, width: 1440, height: 818),
            topInset: 37, notchLeft: 616, notchRight: 824
        ))
        let notch = models.inject(MenuBarView(router: PanelRouter(), notchLayout: layout, playback: NotchPlayback()))
        let openingHeight = NSHostingView(rootView: notch).fittingSize.height
        XCTAssertGreaterThan(openingHeight, 100)
        XCTAssertLessThanOrEqual(openingHeight, layout.expandedMaxHeight)
        try await attachPanel(notch, name: "notch-dashboard", maximumHeight: layout.expandedMaxHeight)
        for preview in [false, true] {
            try await attachPanel(
                models.inject(NotchLauncher(layout: layout, controls: NotchSystemControls(), playback: NotchPlayback(), onToggle: {}))
                    .frame(width: layout.launcherFrame(preview: preview).width,
                           height: layout.launcherFrame(preview: preview).height),
                name: preview ? "notch-preview" : "notch-resting"
            )
        }

        let settings = [
            AnyView(GeneralSettings(placement: .constant(.menuBar), hasNotch: false)),
            AnyView(ShortcutSettings()), AnyView(PermissionSettings())
        ]
        for (index, pane) in settings.enumerated() {
            try await attachPanel(models.inject(pane).preferredColorScheme(.light), name: "settings-\(index)")
        }
        for (text, message, name) in [
            ("A short extracted heading\nA second line of text", nil, "text-extractor-result"),
            (nil, "No text was found in that area. Try a larger or sharper selection.", "text-extractor-error")
        ] as [(String?, String?, String)] {
            try await attachPanel(
                TextExtractorResultView(text: text, message: message, isProcessing: false, onCopy: {}).preferredColorScheme(.light),
                name: name
            )
        }

        let failing = PanelModels(battery: BatteryReading(availability: .noBattery), storage: StorageReading(), brightness: nil)
        failing.battery.refreshBattery()
        try await attachPanel(failing.inject(MenuBarView(router: PanelRouter())), name: "compact-unavailable", maximumHeight: 650)
        try await attachPanel(failing.inject(BatteryMenuPanel()).padding(12).frame(width: 360), name: "no-battery")
        try await attachPanel(failing.inject(StorageMenuPanel()).padding(12).frame(width: 360), name: "no-storage")

        // Exercise the same scroll container with more content than a small display allows.
        try await attachPanel(PanelScrollView(maxHeight: 300) { models.inject(BatteryMenuPanel()).padding(12) }
            .frame(width: 360), name: "small-screen-details", maximumHeight: 300)
    }

    @MainActor
    private func attachPanel<V: View>(_ view: V, name: String, maximumHeight: CGFloat? = nil) async throws {
        // Hosting through AppKit includes native pickers, progress indicators,
        // and scroll views that ImageRenderer cannot capture.
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        var size = host.fittingSize
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        // Content-sized scroll views publish their measured height after layout.
        // Refit the host so the attachment represents the settled popover size.
        for _ in 0..<3 {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
            size = host.fittingSize
            window.setContentSize(size)
            host.frame = NSRect(origin: .zero, size: size)
        }
        if let maximumHeight {
            XCTAssertGreaterThan(size.height, 100, "\(name) must not collapse")
            XCTAssertLessThanOrEqual(size.height, maximumHeight, "\(name) exceeds its height budget")
        }
        host.displayIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        let attachment = XCTAttachment(image: image)
        attachment.name = "\(appBundle.preferredLocalizations.first ?? "unknown")-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func table(language: String, extension ext: String) throws -> [String: Any] {
        let url = try XCTUnwrap(appBundle.url(forResource: "Localizable", withExtension: ext, subdirectory: nil, localization: language))
        XCTAssertTrue(url.path.contains("/\(language).lproj/"), "Unexpected fallback: \(url)")
        let data = try Data(contentsOf: url)
        return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }
}

/// Every model the panels read, without touching the hardware or the network.
@MainActor
private final class PanelModels {
    let appState: AppState
    let battery: BatteryMonitor
    let storage: StorageMonitor
    let audioMixer = AudioMixer(applicationProvider: AudioApplications(), engine: SilentEngine())
    let homebrew = HomebrewManager(executable: nil)
    let releases = GitHubReleaseChecker()
    let loginItem = LoginItem()
    let alerts: SystemAlerts

    init(battery reading: BatteryReading = BatteryReading(availability: .available, percent: 84, state: .pluggedIn,
                                                          watts: -6.9, healthPercent: 98, cycles: 43),
         storage storageReading: StorageReading = StorageReading.decode(totalBytes: 1_000_000_000_000, freeBytes: 420_000_000_000),
         brightness: Double? = 0.4) {
        appState = AppState(keyboardBacklightController: KeyboardBacklightController(
            readBrightness: { brightness }, writeBrightness: { _ in false }
        ))
        battery = BatteryMonitor(startAutomatically: false, readBattery: { reading })
        storage = StorageMonitor(startAutomatically: false, readStorage: { storageReading })
        alerts = SystemAlerts(batteryMonitor: battery, storageMonitor: storage, delivery: NoAlerts())
    }

    func inject(_ view: some View) -> some View {
        view
            .environmentObject(appState)
            .environmentObject(battery)
            .environmentObject(storage)
            .environmentObject(audioMixer)
            .environmentObject(homebrew)
            .environmentObject(releases)
            .environmentObject(loginItem)
            .environmentObject(alerts)
    }

    private struct AudioApplications: AudioApplicationProviding {
        func applications() -> [AudioApplicationInfo] {
            [AudioApplicationInfo(id: 1, name: "Music", bundleID: "com.apple.Music", isAudioActive: true),
             AudioApplicationInfo(id: 2, name: "A browser with a very long application name", bundleID: "com.apple.Safari", isAudioActive: false)]
        }
    }

    private final class SilentEngine: AudioProcessMixingProviding {
        let message: String? = nil
        func allowRetry() {}
        func stop() {}
        func updateApplications(_ applications: [AudioApplication]) {}
        func setVolume(_ volume: Float, for applicationID: pid_t) {}
        func setMuted(_ muted: Bool, for applicationID: pid_t) {}
    }

    private final class NoAlerts: AlertDelivering {
        func requestAuthorization() async -> Bool { false }
        func deliver(identifier: String, title: String, body: String) async {}
        func remove(identifiers: [String]) {}
    }
}
