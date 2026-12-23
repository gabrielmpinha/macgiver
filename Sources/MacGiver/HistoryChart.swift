import Charts
import SwiftUI

struct HistoryPoint: Identifiable {
    var id: Date { date }
    let date: Date
    let value: Double
    /// Points in different segments are not joined: the Mac slept or a reading failed.
    let segment: Int
}

enum HistoryRange: Int, CaseIterable, Identifiable {
    case quarterHour = 15
    case hour = 60
    case sixHours = 360

    var id: Self { self }
    var title: LocalizedStringKey {
        switch self {
        case .quarterHour: "15m"
        case .hour: "1h"
        case .sixHours: "6h"
        }
    }

    func start(from date: Date) -> Date { date.addingTimeInterval(-Double(rawValue * 60)) }
}

struct HistoryRangePicker: View {
    @Binding var range: HistoryRange

    var body: some View {
        Picker("History range", selection: $range) {
            ForEach(HistoryRange.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
    }
}

struct HistoryChart: View {
    let title: LocalizedStringKey
    let points: [HistoryPoint]
    let range: HistoryRange
    let end: Date
    let valueDomain: ClosedRange<Double>
    let tint: Color
    let format: (Double) -> String
    @State private var hoveredDate: Date?

    private var domain: ClosedRange<Date> { range.start(from: end)...max(end, points.last?.date ?? end) }

    private var selected: HistoryPoint? {
        guard let hoveredDate else { return nil }
        let nearest = points.min { abs($0.date.timeIntervalSince(hoveredDate)) < abs($1.date.timeIntervalSince(hoveredDate)) }
        return nearest.flatMap { abs($0.date.timeIntervalSince(hoveredDate)) <= 65 ? $0 : nil }
    }

    var body: some View {
        let highlighted = selected ?? points.last
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let selected { Text(selected.date, format: .dateTime.hour().minute()) } else { Text("Now") }
                Spacer()
                Text(highlighted.map { format($0.value) } ?? "—").foregroundStyle(.primary)
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)

            Chart {
                ForEach(points) { point in
                    AreaMark(x: .value("Time", point.date),
                             yStart: .value("Base", max(0, valueDomain.lowerBound)),
                             yEnd: .value("Value", point.value),
                             series: .value("Segment", point.segment))
                        .foregroundStyle(tint.opacity(0.16))
                    LineMark(x: .value("Time", point.date), y: .value("Value", point.value),
                             series: .value("Segment", point.segment))
                        .foregroundStyle(tint)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
                if let highlighted {
                    PointMark(x: .value("Time", highlighted.date), y: .value("Value", highlighted.value))
                        .foregroundStyle(tint)
                        .symbolSize(28)
                }
                if let selected {
                    RuleMark(x: .value("Time", selected.date)).foregroundStyle(.secondary.opacity(0.4))
                }
            }
            .chartXScale(domain: domain)
            .chartYScale(domain: valueDomain)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                    AxisValueLabel(format: .dateTime.hour().minute())
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine().foregroundStyle(.primary.opacity(0.1))
                    if let number = value.as(Double.self) { AxisValueLabel { Text(format(number)) } }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onContinuousHover { phase in
                            guard case .active(let location) = phase, let plot = proxy.plotFrame else {
                                hoveredDate = nil
                                return
                            }
                            hoveredDate = proxy.value(atX: location.x - geometry[plot].origin.x)
                        }
                }
            }
            .overlay {
                if points.isEmpty { Text("Waiting for readings…").font(.caption).foregroundStyle(.secondary) }
            }
            .frame(height: 116)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(title))
            .accessibilityValue(accessibilitySummary)
        }
    }

    private var accessibilitySummary: Text {
        guard let last = points.last, let low = points.map(\.value).min(), let high = points.map(\.value).max() else {
            return Text("Waiting for readings…")
        }
        return Text("Now \(format(last.value)), lowest \(format(low)), highest \(format(high))")
    }
}
