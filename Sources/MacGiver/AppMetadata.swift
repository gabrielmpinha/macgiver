import AppKit

enum AppMetadata {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"
    }

    @MainActor
    static func showAbout() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "MacGiver",
            .applicationVersion: version,
            .credits: NSAttributedString(string: String(localized: "Native macOS utilities by Gabriel Pinheiro"))
        ])
    }

    @MainActor
    static func openHelp() {
        NSWorkspace.shared.open(URL(string: "https://github.com/gabrielmpinha/macgiver#usage")!)
    }
}
