import AppKit
import SwiftUI

struct VolumeMenuPanel: View {
    @EnvironmentObject private var mixer: AudioMixer
    var onBack: () -> Void = {}

    var body: some View {
        PanelPage(title: "App volume", onBack: onBack) {
            IconButton(title: "Refresh applications", symbol: "arrow.clockwise") { mixer.refresh(retryingFailures: true) }
                .keyboardShortcut("r", modifiers: .command)
        } content: {
            if let message = mixer.message {
                Notice(message: message) {
                    Button("Open System Settings") { MacPermission.audioCapture.openSettings() }
                }
            }
            if mixer.applications.isEmpty {
                ContentUnavailableView("No audio applications found", systemImage: "waveform.slash",
                                       description: Text("Open an app that can play audio, then refresh the mixer."))
                    .frame(minHeight: 180)
            } else {
                section("Playing", applications: mixer.applications.filter(\.isAudioActive))
                section("Not playing", applications: mixer.applications.filter { !$0.isAudioActive })
                Text("MacGiver remembers each level. macOS asks for System Audio Recording permission the first time you change one.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
        .task { mixer.refresh(retryingFailures: true) }
    }

    @ViewBuilder
    private func section(_ title: LocalizedStringKey, applications: [AudioApplication]) -> some View {
        if !applications.isEmpty {
            PanelSection(title: title) {
                ForEach(applications) { application in
                    if application.id != applications.first?.id { RowDivider(inset: 44) }
                    VolumeApplicationRow(application: application)
                }
            }
        }
    }
}

private struct VolumeApplicationRow: View {
    @EnvironmentObject private var mixer: AudioMixer
    let application: AudioApplication
    @State private var icon: CGImage?

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let icon { Image(decorative: icon, scale: 2).resizable() } else { Image(systemName: "app.fill").foregroundStyle(.secondary) }
            }
            .frame(width: 24, height: 24)
            .accessibilityHidden(true)

            Text(application.name)
                .font(.callout)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(application.name)

            Slider(value: Binding(get: { Double(application.volume) },
                                  set: { mixer.setVolume($0, for: application.id) }), in: 0...1)
                .controlSize(.small)
                .frame(width: 104)
                .opacity(application.isMuted ? 0.5 : 1)
                .accessibilityLabel("Volume for \(application.name)")
                .accessibilityValue(application.isMuted ? Text("Muted") : Text(verbatim: percentText))

            Text(application.isMuted ? "—" : percentText)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .trailing)
                .accessibilityHidden(true)

            Button {
                mixer.toggleMute(for: application.id)
            } label: {
                Image(systemName: application.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.caption)
                    .foregroundStyle(application.isMuted ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(application.isMuted ? "Unmute \(application.name)" : "Mute \(application.name)")
            .accessibilityLabel(application.isMuted ? "Unmute \(application.name)" : "Mute \(application.name)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .accessibilityElement(children: .contain)
        .task(id: application.bundleID) {
            let loaded = await ApplicationIcon.load(id: application.id, bundleID: application.bundleID)
            if !Task.isCancelled { icon = loaded }
        }
    }

    private var percentText: String { BatteryReading.formatPercent(Double(application.volume) * 100) }
}

/// Loads icons away from the main thread: macOS renders them in a separate
/// service, and waiting for it would freeze the panel.
private enum ApplicationIcon {
    private static let queue = DispatchQueue(label: "MacGiver.application-icons", qos: .userInitiated)

    static func load(id: pid_t, bundleID: String?) async -> CGImage? {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: render(id: id, bundleID: bundleID)) }
        }
    }

    /// Prefers the running copy, which may live outside the Applications folder.
    private static func render(id: pid_t, bundleID: String?) -> CGImage? {
        let icon: NSImage?
        if let running = NSRunningApplication(processIdentifier: id),
           bundleID == nil || running.bundleIdentifier == bundleID,
           let runningIcon = running.icon {
            icon = runningIcon
        } else {
            icon = bundleID
                .flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
                .map { NSWorkspace.shared.icon(forFile: $0.path) }
        }
        // Drawing at twice the displayed 24 points keeps Retina displays sharp.
        var rect = NSRect(x: 0, y: 0, width: 48, height: 48)
        return icon?.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }
}
