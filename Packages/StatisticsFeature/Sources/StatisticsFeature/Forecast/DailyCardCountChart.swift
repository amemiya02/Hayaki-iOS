import Charts
import HayakiAppearance
import SwiftUI

/// A bar chart of cards per day (or their running total) that can be
/// scrubbed for a day's exact count and scrolls when the range is long.
/// Overdue cards are one bar to the left of today, with their number on it.
struct DailyCardCountChart: View {
    let days: [DailyCardCount]
    let range: ClosedRange<Int>
    /// Cards due before the range, which the running total starts from.
    var overdue = 0
    let cumulative: Bool
    let title: Text
    /// The meaning color of the cards counted, such as Due or New.
    let color: Color
    /// Whether the chart opens on its last days when the range is too long to
    /// fit, instead of its first.
    var opensOnLastDays = false
    @Binding var position: Double?
    @ScaledMetric(relativeTo: .caption) private var textScale = 1.0
    @Environment(\.hayakiTheme) private var theme
    @Environment(\.locale) private var locale

    private static let height = 180.0
    /// What the axis under the plot and the overdue number above the bars take of the height.
    private static let axisHeight = 20.0
    private static let numberHeight = 20.0

    private var span: DailyChartSpan { DailyChartSpan(days: range, hasOverdue: overdue > 0) }

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            // The axis title sits above the chart rather than in
            // chartYAxisLabel, which the scrolling plot area clipped.
            title
                .font(.caption)
                .foregroundStyle(SemanticColor.secondaryInk)
            chart
        }
    }

    private var chart: some View {
        let runningTotal = cumulative ? RunningTotal(days.map { ($0.offset, $0.count) }, over: range, startingAt: overdue) : nil
        let busiestDay = days.map(\.count).max() ?? 0
        let bar = OverdueBar(count: overdue, busiestDay: cumulative ? 0 : busiestDay)
        let top = max(bar.height, Double(runningTotal?.points.last?.total ?? busiestDay))
        let selection = position.map(span.selection)
        return Chart {
            if let x = span.overduePosition {
                overdueMarks(bar, at: x, top: top)
            }
            if let runningTotal {
                runningTotalMarks(runningTotal, selection: selection)
            } else {
                ForEach(days) { day in
                    RectangleMark(
                        xStart: .value(Text("Day", bundle: .module), Double(day.offset) - 0.4),
                        xEnd: .value(Text("Day", bundle: .module), Double(day.offset) + 0.4),
                        yStart: .value("Cards", 0),
                        yEnd: .value("Cards", day.count)
                    )
                    .foregroundStyle(color)
                    .accessibilityLabel(relativeDay(day.offset))
                    .accessibilityValue(Text(day.count, format: .number))
                }
            }
            if let selection {
                RuleMark(x: .value(Text("Day", bundle: .module), axisPosition(of: selection)))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                    .annotation(position: .top, spacing: 4, overflowResolution: calloutOverflow) {
                        callout(selection)
                    }
            }
        }
        .overdueValueScale(overdue > 0 ? top / (1 - Self.numberHeight * textScale / (Self.height - Self.axisHeight)) : nil)
        .chartXSelection(value: $position)
        .modifier(DailyChartAxes(span: span, opensOnLastDays: opensOnLastDays, top: overdue > 0 ? top : .infinity))
        .frame(height: Self.height)
    }

    /// The Overdue bar, lighter than the days to come. Its number stands above
    /// all bars, tied to its own by a thin line when that one is short.
    @ChartContentBuilder
    private func overdueMarks(_ bar: OverdueBar, at x: Double, top: Double) -> some ChartContent {
        RectangleMark(
            xStart: .value(Text("Day", bundle: .module), x - 0.4),
            xEnd: .value(Text("Day", bundle: .module), x + 0.4),
            yStart: .value("Cards", 0.0),
            yEnd: .value("Cards", bar.height)
        )
        .foregroundStyle(color.opacity(0.55))
        .accessibilityLabel(Text("Overdue", bundle: .module, comment: "Future Due: the bar and the row of the cards that were due before today."))
        .accessibilityValue(Text(bar.count, format: .number))
        if bar.isCut {
            RuleMark(
                xStart: .value(Text("Day", bundle: .module), x - 0.5),
                xEnd: .value(Text("Day", bundle: .module), x + 0.5),
                y: .value("Cards", bar.height * 0.9)
            )
            .foregroundStyle(theme.surface)
            .lineStyle(StrokeStyle(lineWidth: 2))
            .accessibilityHidden(true)
        }
        RuleMark(x: .value(Text("Day", bundle: .module), x), yStart: .value("Cards", bar.height), yEnd: .value("Cards", top))
            .foregroundStyle(color.opacity(0.55))
            .lineStyle(StrokeStyle(lineWidth: 1))
            .accessibilityHidden(true)
        RectangleMark(
            xStart: .value(Text("Day", bundle: .module), x - 0.4),
            xEnd: .value(Text("Day", bundle: .module), x + 0.4),
            yStart: .value("Cards", 0.0),
            yEnd: .value("Cards", top)
        )
        .foregroundStyle(.clear)
        .accessibilityHidden(true)
        .annotation(position: .top, alignment: .leading, spacing: 2) {
            Text(verbatim: ForecastReading.overdueText(bar.count, locale: locale))
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                // The line of today would run through it.
                .background(theme.surface)
        }
    }

    private func runningTotalMarks(_ runningTotal: RunningTotal, selection: DailyChartSpan.Selection?) -> RunningTotalMarks {
        let selected: RunningTotalMarks.Value? = if case .day(let day) = selection {
            .init(x: Double(day), total: Double(runningTotal.total(on: day)))
        } else {
            nil
        }
        return RunningTotalMarks(
            values: runningTotal.points.map { point in
                .init(
                    x: Double(point.day), total: Double(point.total),
                    spoken: point.isCounted ? (relativeDay(point.day), Text(point.total, format: .number)) : nil
                )
            },
            color: color,
            selected: selected
        )
    }

    private func axisPosition(of selection: DailyChartSpan.Selection) -> Double {
        switch selection {
        case .overdue: span.overduePosition ?? span.domain.lowerBound
        case .day(let day): Double(day)
        }
    }

    private func callout(_ selection: DailyChartSpan.Selection) -> ChartCallout {
        guard case .day(let selected) = selection else {
            return ChartCallout(title: Text("Overdue", bundle: .module), value: Text(overdue, format: .number))
        }
        let count = days.first { $0.offset == selected }?.count ?? 0
        let total = days.lazy.filter { $0.offset <= selected }.reduce(overdue) { $0 + $1.count }
        return ChartCallout(
            title: relativeDay(selected),
            value: Text(cumulative ? total : count, format: .number),
            details: cumulative ? [] : [(Text("Running Total", bundle: .module), Text(total, format: .number))]
        )
    }
}

private extension View {
    /// Ends the value axis at `end`, or where the system would.
    @ViewBuilder
    func overdueValueScale(_ end: Double?) -> some View {
        if let end {
            chartYScale(domain: 0...end)
        } else {
            self
        }
    }
}
