import ApplicationServices
import AppKit
import CoreGraphics
import Foundation
import SwiftUI

enum MacPermission: String, CaseIterable, Hashable, Identifiable, Sendable {
    case screenRecording
    case accessibility
    case audioCapture

    var id: Self { self }

    var titleKey: String {
        switch self {
        case .screenRecording: "Screen Recording"
        case .accessibility: "Accessibility"
        case .audioCapture: "System Audio Recording"
        }
    }

    var detailKey: String {
        switch self {
        case .screenRecording: "Required by Text Extractor to capture the selected display locally."
        case .accessibility: "Required by Keyboard Lock to intercept keyboard input."
        case .audioCapture: "Required by the per-application volume mixer. macOS does not expose a reliable preflight status for this permission."
        }
    }

    var iconName: String {
        switch self {
        case .screenRecording: "record.circle"
        case .accessibility: "accessibility"
        case .audioCapture: "waveform"
        }
    }

    var settingsURL: URL {
        switch self {
        case .accessibility:
            return Self.url("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        case .screenRecording, .audioCapture:
            // System Audio Recording is listed with Screen & System Audio
            // Recording on current macOS releases.
            return Self.url("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        }
    }

    private static func url(_ string: String) -> URL {
        guard let url = URL(string: string) else {
            preconditionFailure("Invalid System Settings URL: \(string)")
        }
        return url
    }
}

enum PermissionStatus: Equatable, Sendable {
    case granted
    case notGranted
    case unknown

    var titleKey: String {
        switch self {
        case .granted: "Granted"
        case .notGranted: "Not enabled"
        case .unknown: "Unknown"
        }
    }

    var tint: Color {
        switch self {
        case .granted: .green
        case .notGranted: .orange
        case .unknown: .secondary
        }
    }
}

protocol PermissionStatusProviding {
    func status(for permission: MacPermission) -> PermissionStatus
}

struct SystemPermissionStatusProvider: PermissionStatusProviding {
    private let screenRecordingStatus: @Sendable () -> Bool
    private let accessibilityStatus: @Sendable () -> Bool

    init(
        screenRecordingStatus: @escaping @Sendable () -> Bool = { CGPreflightScreenCaptureAccess() },
        accessibilityStatus: @escaping @Sendable () -> Bool = { AXIsProcessTrusted() }
    ) {
        self.screenRecordingStatus = screenRecordingStatus
        self.accessibilityStatus = accessibilityStatus
    }

    func status(for permission: MacPermission) -> PermissionStatus {
        switch permission {
        case .screenRecording: screenRecordingStatus() ? .granted : .notGranted
        case .accessibility: accessibilityStatus() ? .granted : .notGranted
        case .audioCapture: .unknown
        }
    }
}

@MainActor
protocol SystemSettingsOpening {
    @discardableResult
    func open(_ url: URL) -> Bool
}

@MainActor
struct WorkspaceSystemSettingsOpener: SystemSettingsOpening {
    @discardableResult
    func open(_ url: URL) -> Bool {
        NSWorkspace.shared.open(url)
    }
}

@MainActor
final class PermissionCenter: ObservableObject {
    @Published private(set) var statuses: [MacPermission: PermissionStatus] = Dictionary(
        uniqueKeysWithValues: MacPermission.allCases.map { ($0, .unknown) }
    )

    private let statusProvider: any PermissionStatusProviding
    private let settingsOpener: any SystemSettingsOpening

    init(
        statusProvider: any PermissionStatusProviding = SystemPermissionStatusProvider(),
        settingsOpener: any SystemSettingsOpening = WorkspaceSystemSettingsOpener()
    ) {
        self.statusProvider = statusProvider
        self.settingsOpener = settingsOpener
    }

    func status(for permission: MacPermission) -> PermissionStatus {
        statuses[permission] ?? .unknown
    }

    func refresh() {
        for permission in MacPermission.allCases {
            statuses[permission] = statusProvider.status(for: permission)
        }
    }

    @discardableResult
    func openSettings(for permission: MacPermission) -> Bool {
        settingsOpener.open(permission.settingsURL)
    }
}

struct PermissionCenterView: View {
    @ObservedObject var permissionCenter: PermissionCenter

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Permission Center", systemImage: "checkmark.shield")
                    .font(.headline)
                Spacer()
                Button("Refresh") {
                    permissionCenter.refresh()
                }
                .buttonStyle(.borderless)
                .help("Refresh permission status")
            }

            Text("MacGiver never requests permissions when it opens. Refresh after changing a permission in System Settings.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(MacPermission.allCases) { permission in
                PermissionRow(
                    permission: permission,
                    status: permissionCenter.status(for: permission),
                    openSettings: { permissionCenter.openSettings(for: permission) }
                )
            }
        }
        .task {
            // The read-only preflight checks run only when Settings is shown.
            permissionCenter.refresh()
        }
    }
}

private struct PermissionRow: View {
    let permission: MacPermission
    let status: PermissionStatus
    let openSettings: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: permission.iconName)
                .frame(width: 18)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(LocalizedStringKey(permission.titleKey))
                        .font(.body.weight(.medium))
                    Spacer(minLength: 8)
                    Text(LocalizedStringKey(status.titleKey))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(status.tint)
                }
                Text(LocalizedStringKey(permission.detailKey))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button("Open Settings", action: openSettings)
                .buttonStyle(.link)
                .controlSize(.small)
                .help("Open the matching Privacy & Security panel")
        }
        .accessibilityElement(children: .combine)
    }
}
