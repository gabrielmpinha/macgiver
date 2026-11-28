import SwiftUI

enum NotchPalette {
    static let surface = Color(red: 0.065, green: 0.067, blue: 0.085)
    static let accent = Color(red: 0.72, green: 0.73, blue: 1)
    static let battery = Color(red: 0.48, green: 0.88, blue: 0.73)
    static let storage = Color(red: 0.59, green: 0.77, blue: 1)
}

struct NotchLauncher: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var battery: BatteryMonitor
    @State private var isHovered = false
    let width: CGFloat
    let onExpand: () -> Void

    var body: some View {
        Button(action: onExpand) {
            HStack(spacing: 6) {
                Image(systemName: appState.menuBarSymbolName)
                    .foregroundStyle(appState.keepAwakeEnabled || appState.keyboardLockEnabled
                                     ? NotchPalette.accent : .white.opacity(0.8))
                    .frame(width: 20)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.white.opacity(isHovered ? 1 : 0.50))
                Spacer(minLength: 0)
                if battery.reading.percent != nil {
                    Text(battery.reading.percentText)
                        .monospacedDigit()
                        .foregroundStyle(battery.reading.state == .charging ? NotchPalette.battery : .white)
                        .lineLimit(1)
                }
            }
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 13)
            .frame(width: width, height: NotchLayout.compactHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background {
            UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12)
                .fill(isHovered ? NotchPalette.surface : .black)
        }
        .onHover { isHovered = $0 }
        .help("Open MacGiver")
        .accessibilityLabel("Open MacGiver")
        .accessibilityValue(battery.reading.percent == nil ? Text("") : Text("Battery: \(battery.reading.percentText)"))
    }
}

struct NotchMetrics: View {
    @EnvironmentObject private var battery: BatteryMonitor
    @EnvironmentObject private var storage: StorageMonitor
    let onBattery: () -> Void
    let onStorage: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            metric("Battery", value: battery.reading.percentText, detail: battery.reading.state.localizedTitle,
                   symbol: "battery.75percent", tint: NotchPalette.battery, action: onBattery)
            metric("Free space", value: storage.reading.freeText,
                   detail: storage.reading.usedPercent == nil
                       ? String(localized: "Storage unavailable")
                       : String(localized: "\(storage.reading.usedPercentText) used",
                                comment: "Used disk percentage in the compact storage tile."),
                   symbol: "internaldrive.fill", tint: NotchPalette.storage, action: onStorage)
        }
    }

    private func metric(_ title: LocalizedStringKey, value: String, detail: String, symbol: String,
                        tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 7) {
                    Image(systemName: symbol)
                        .foregroundStyle(tint)
                        .accessibilityHidden(true)
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                Text(value)
                    .font(.system(size: 25, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(SummaryButtonStyle(tint: tint))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(verbatim: "\(value), \(detail)"))
    }
}

struct NotchToolButton: View {
    let title: LocalizedStringKey
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(NotchPalette.accent)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption.weight(.medium))
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.center)
            }
            .padding(6)
            .frame(maxWidth: .infinity, minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(SummaryButtonStyle(tint: NotchPalette.accent))
    }
}

struct NotchIconButton: View {
    let title: LocalizedStringKey
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 29, height: 29)
                .contentShape(Rectangle())
        }
        .buttonStyle(SummaryButtonStyle(tint: NotchPalette.accent))
        .help(Text(title))
        .accessibilityLabel(Text(title))
    }
}
