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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showStatus = false
    let layout: NotchLayout
    let isPreviewing: Bool
    let onExpand: () -> Void

    private var sideWidth: CGFloat { (layout.previewWidth - layout.notchWidth) / 2 }
    private var charging: Bool { battery.reading.state == .charging }
    private var hasActiveUtility: Bool { appState.keepAwakeEnabled || appState.keyboardLockEnabled }

    var body: some View {
        let size = layout.launcherFrame(preview: isPreviewing).size
        Button(action: onExpand) {
            HStack(spacing: 0) {
                if isPreviewing {
                    Image(systemName: hasActiveUtility ? appState.menuBarSymbolName : "wrench.and.screwdriver.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(hasActiveUtility ? NotchPalette.accent : Color.white.opacity(0.86))
                        .frame(width: sideWidth)
                        .offset(x: showStatus || reduceMotion ? 0 : 7)

                    Spacer(minLength: 0)

                    HStack(spacing: 4) {
                        if let percent = battery.reading.percent {
                            Image(systemName: charging ? "battery.100percent.bolt" : batterySymbol(for: percent))
                                .foregroundStyle(charging ? NotchPalette.battery : Color.white.opacity(0.78))
                            Text(battery.reading.percentText)
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: sideWidth)
                    .offset(x: showStatus || reduceMotion ? 0 : -7)
                }
            }
            .frame(width: size.width, height: layout.notchHeight)
            .opacity(showStatus || reduceMotion ? 1 : 0)
            .accessibilityHidden(true)
            .frame(width: size.width, height: size.height, alignment: .top)
            .background {
                UnevenRoundedRectangle(
                    bottomLeadingRadius: isPreviewing ? 14 : 7,
                    bottomTrailingRadius: isPreviewing ? 14 : 7
                )
                .fill(.black)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open MacGiver")
        .accessibilityValue(battery.reading.percent == nil ? Text("") : Text("Battery: \(battery.reading.percentText)"))
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                showStatus = true
            }
        }
    }

    private func batterySymbol(for percent: Double) -> String {
        switch percent {
        case ..<15: "battery.0percent"
        case ..<38: "battery.25percent"
        case ..<63: "battery.50percent"
        case ..<88: "battery.75percent"
        default: "battery.100percent"
        }
    }
}

struct NotchDashboardShape: Shape {
    static let shoulderHeight: CGFloat = 20
    let notchWidth: CGFloat

    func path(in rect: CGRect) -> Path {
        let shoulder = Self.shoulderHeight
        let left = rect.midX - notchWidth / 2
        let right = rect.midX + notchWidth / 2
        let radius = min(24, rect.width / 2, max(0, (rect.height - shoulder) / 2))

        return Path { path in
            path.move(to: CGPoint(x: left, y: 0))
            path.addLine(to: CGPoint(x: right, y: 0))
            path.addCurve(to: CGPoint(x: rect.maxX, y: shoulder),
                          control1: CGPoint(x: right + 12, y: shoulder),
                          control2: CGPoint(x: rect.maxX, y: 0))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
            path.addQuadCurve(to: CGPoint(x: rect.maxX - radius, y: rect.maxY),
                              control: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: radius, y: rect.maxY))
            path.addQuadCurve(to: CGPoint(x: 0, y: rect.maxY - radius),
                              control: CGPoint(x: 0, y: rect.maxY))
            path.addLine(to: CGPoint(x: 0, y: shoulder))
            path.addCurve(to: CGPoint(x: left, y: 0),
                          control1: CGPoint(x: 0, y: 0),
                          control2: CGPoint(x: left - 12, y: shoulder))
            path.closeSubpath()
        }
    }
}

struct NotchMetrics: View {
    @EnvironmentObject private var battery: BatteryMonitor
    @EnvironmentObject private var storage: StorageMonitor
    let onBattery: () -> Void
    let onStorage: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            metric("Battery", value: battery.reading.percentText, detail: battery.reading.state.localizedTitle,
                   symbol: "battery.75percent", tint: NotchPalette.battery, action: onBattery)
            Divider().frame(height: 44).accessibilityHidden(true)
            metric("Free space", value: storage.reading.freeText,
                   detail: storage.reading.usedPercent == nil
                       ? String(localized: "Storage unavailable")
                       : String(localized: "\(storage.reading.usedPercentText) used",
                                comment: "Used disk percentage in the compact storage tile."),
                   symbol: "internaldrive.fill", tint: NotchPalette.storage, action: onStorage)
        }
        .padding(4)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
    }

    private func metric(_ title: LocalizedStringKey, value: String, detail: String, symbol: String,
                        tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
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
                    .font(.system(size: 23, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(NotchButtonStyle(tint: tint))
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
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
            }
            .padding(6)
            .frame(maxWidth: .infinity, minHeight: 47)
            .contentShape(Rectangle())
        }
        .buttonStyle(NotchButtonStyle(tint: NotchPalette.accent))
    }
}

private struct NotchButtonStyle: ButtonStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        Surface(configuration: configuration, tint: tint)
    }

    private struct Surface: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .background(tint.opacity(configuration.isPressed ? 0.16 : isHovered ? 0.09 : 0),
                            in: RoundedRectangle(cornerRadius: 10))
                .onHover { isHovered = $0 }
        }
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
