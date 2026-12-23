import AppKit
import SwiftUI

struct StorageMenuPanel: View {
    @EnvironmentObject private var monitor: StorageMonitor
    var onBack: () -> Void = {}
    @State private var range = HistoryRange.hour
    private var reading: StorageReading { monitor.reading }

    var body: some View {
        PanelPage(title: "Storage", onBack: onBack) {
            IconButton(title: "Refresh", symbol: "arrow.clockwise", action: monitor.refreshStorage)
                .keyboardShortcut("r", modifiers: .command)
        } content: {
            if let percent = reading.usedPercent, let total = reading.totalBytes {
                summary(percent)
                history(total: Double(total))
                Button("Manage Storage…") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.Storage")!)
                }
                .frame(maxWidth: .infinity)
            } else {
                ContentUnavailableView("Storage unavailable", systemImage: "internaldrive",
                                       description: Text("Mac storage history will appear when readings become available."))
                    .frame(minHeight: 180)
            }
        }
        .task { monitor.refreshStorage() }
    }

    private func summary(_ percent: Double) -> some View {
        PanelSection {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(reading.freeText)
                        .font(.largeTitle.weight(.semibold))
                        .monospacedDigit()
                    Text("available").foregroundStyle(.secondary)
                    Spacer()
                }
                CapacityBar(percent: percent, tint: reading.tint)
            }
            .padding(12)
            .accessibilityElement(children: .combine)
            RowDivider()
            ValueRow(title: "Used", value: "\(reading.usedText) · \(reading.usedPercentText)")
            RowDivider()
            ValueRow(title: "Total capacity", value: reading.totalText)
        }
    }

    private func history(total: Double) -> some View {
        let points = monitor.history.points(since: range.start(from: reading.date))
        return PanelSection(title: "Storage history") {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Spacer()
                    HistoryRangePicker(range: $range)
                }
                HistoryChart(
                    title: "Storage used", points: points, range: range, end: reading.date,
                    valueDomain: domain(points), tint: .accentColor,
                    format: { StorageReading.formatBytes(Int64($0 / 100 * total)) }
                )
                Text("Usage sampled while MacGiver is running.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)
        }
    }

    /// Changes are small next to the whole disk, so zoom to the sampled range.
    private func domain(_ points: [HistoryPoint]) -> ClosedRange<Double> {
        let values = points.map(\.value)
        let low = values.min() ?? 0, high = values.max() ?? 100
        let margin = max(0.5, (high - low) * 0.25)
        return max(0, low - margin)...min(100, high + margin)
    }
}

extension StorageReading {
    var tint: Color { (usedPercent ?? 0) >= 90 ? .red : .accentColor }
}
