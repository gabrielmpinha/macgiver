import SwiftUI

struct BatteryMenuPanel: View {
    private enum Metric: Hashable { case charge, power }

    @EnvironmentObject private var monitor: BatteryMonitor
    var onBack: () -> Void = {}
    @State private var range = HistoryRange.hour
    @State private var metric = Metric.charge
    private var reading: BatteryReading { monitor.reading }

    var body: some View {
        PanelPage(title: "Battery", onBack: onBack) {
            IconButton(title: "Refresh", symbol: "arrow.clockwise", action: monitor.refreshBattery)
                .keyboardShortcut("r", modifiers: .command)
        } content: {
            if reading.availability == .available {
                summary
                details
                history
            } else {
                ContentUnavailableView {
                    Label(reading.unavailableTitle, systemImage: "battery.0percent")
                } description: {
                    Text("Mac battery history will appear when readings become available.")
                }
                .frame(minHeight: 180)
            }
        }
        .task { monitor.refreshBattery() }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(reading.percentText)
                    .font(.largeTitle.weight(.semibold))
                    .monospacedDigit()
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text(reading.state.localizedTitle).font(.callout.weight(.medium))
                    if let detail = reading.timeDetail {
                        Text(detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if let percent = reading.percent { CapacityBar(percent: percent, tint: reading.tint) }
        }
        .padding(12)
        .background { TileBackground() }
        .accessibilityElement(children: .combine)
    }

    private var details: some View {
        PanelSection {
            ValueRow(title: "Battery power", value: reading.powerText, detail: reading.flowText)
            RowDivider()
            ValueRow(title: "Health", value: reading.healthPercent.map { BatteryReading.formatPercent($0) } ?? "—")
                .help("Estimated capacity compared with the battery's design capacity.")
            RowDivider()
            ValueRow(title: "Cycles", value: reading.cycles.map { $0.formatted() } ?? "—")
                .help("One cycle equals using 100% of the battery's capacity, across one or more charges.")
        }
    }

    private var history: some View {
        PanelSection(title: "Energy history") {
            VStack(alignment: .leading, spacing: 10) {
                // Longer translations do not fit on one line.
                ViewThatFits(in: .horizontal) {
                    HStack {
                        metricPicker
                        Spacer(minLength: 8)
                        HistoryRangePicker(range: $range)
                    }
                    VStack(alignment: .leading) {
                        metricPicker
                        HistoryRangePicker(range: $range)
                    }
                }
                let points = monitor.history.points(since: range.start(from: reading.date), power: metric == .power)
                HistoryChart(
                    title: metric == .power ? "Battery power" : "Charge level",
                    points: points, range: range, end: reading.date,
                    valueDomain: metric == .power ? powerDomain(points) : 0...100,
                    tint: metric == .power ? .accentColor : .green,
                    format: { metric == .power ? BatteryReading.formatPower($0) : BatteryReading.formatPercent($0) }
                )
                if metric == .power {
                    Text("Positive power = leaving battery · negative = charging")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(12)
        }
    }

    private var metricPicker: some View {
        Picker("Measurement", selection: $metric) {
            Text("Charge").tag(Metric.charge)
            Text("Power").tag(Metric.power)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
    }

    private func powerDomain(_ points: [HistoryPoint]) -> ClosedRange<Double> {
        let values = points.map(\.value)
        return min(0, (values.min() ?? 0) * 1.2)...max(5, (values.max() ?? 0) * 1.2)
    }
}

extension BatteryReading {
    var tint: Color { isLow ? .red : .green }

    var unavailableTitle: String {
        availability == .noBattery ? String(localized: "No built-in battery") : String(localized: "Battery unavailable")
    }

    /// Only a running estimate adds something to the charging state.
    var timeDetail: String? {
        switch state {
        case .charging: String(localized: "\(timeText) until full", comment: "Compact battery time estimate.")
        case .discharging: String(localized: "\(timeText) left", comment: "Compact battery time estimate.")
        default: nil
        }
    }
}
