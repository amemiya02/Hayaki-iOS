import Charts
import HayakiAppearance
import SwiftUI

/// How a daily chart scrolls: a chart longer than `visibleDays` shows that
/// many days at a time and scrolls sideways, keeping its value axis in place.
public enum DailyChartScrolling {
    public static let visibleDays = 92

    /// The number of days shown at once, or `nil` when the whole range fits.
    public static func visibleLength(for range: ClosedRange<Int>) -> Int? {
        range.count > visibleDays ? visibleDays : nil
    }

    /// The first day of a scrolled window whose last day is `lastDay`, for
    /// charts that open on their most recent days.
    public static func firstVisibleDay(endingAt lastDay: Int) -> Int {
        lastDay - visibleDays + 1
    }
}

/// The horizontal axis of a daily chart: its days, and to the left of them the
/// place of the Overdue bar when there is one. That place is no day, so it
/// never makes a chart scroll that would fit without it.
struct DailyChartSpan: Equatable {
    let days: ClosedRange<Int>
    var hasOverdue = false

    /// The middle of the Overdue bar. The gap after it stays the same width on
    /// screen however many days are shown.
    var overduePosition: Double? {
        guard hasOverdue else { return nil }
        return Double(days.lowerBound) - max(2, Double(min(days.count, DailyChartScrolling.visibleDays)) / 16)
    }

    var domain: ClosedRange<Double> {
        ((overduePosition ?? Double(days.lowerBound)) - 0.5)...(Double(days.upperBound) + 0.5)
    }

    /// How much of the domain is shown at once, or `nil` when all of it fits.
    var visibleLength: Double? {
        let beforeFirstDay = Double(days.lowerBound) - 0.5 - domain.lowerBound
        return DailyChartScrolling.visibleLength(for: days).map { Double($0) + beforeFirstDay }
    }

    /// Where a scrolled chart opens: on its last days, or at its first day and
    /// the Overdue bar.
    func opening(onLastDays: Bool) -> Double {
        onLastDays ? Double(DailyChartScrolling.firstVisibleDay(endingAt: days.upperBound)) - 0.5 : domain.lowerBound
    }

    /// The Overdue bar or the day at a position on the axis, such as where a finger is.
    func selection(at position: Double) -> Selection {
        if let overduePosition, position < (overduePosition + Double(days.lowerBound)) / 2 { return .overdue }
        return .day(min(max(Int(position.rounded()), days.lowerBound), days.upperBound))
    }

    enum Selection: Equatable {
        case overdue
        case day(Int)
    }
}

/// The value callout shown above a chart while a finger scrubs across it.
struct ChartCallout: View {
    let title: Text
    let value: Text
    /// Smaller label and value lines under the main value, such as a running total.
    var details: [(label: Text, value: Text)] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            title
                .font(.caption)
                .foregroundStyle(SemanticColor.secondaryInk)
            value
                .font(.headline)
                .monospacedDigit()
            ForEach(details.indices, id: \.self) { index in
                HStack(spacing: 4) {
                    details[index].label
                    details[index].value.monospacedDigit()
                }
                .font(.caption)
                .foregroundStyle(SemanticColor.secondaryInk)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: .rect(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The axes of a daily chart: "30 days ago" and "Today" at the ends of the
/// past, and round numbers of days elsewhere. A chart longer than
/// `DailyChartScrolling.visibleDays` scrolls sideways; the PDF report always
/// shows the whole range.
struct DailyChartAxes: ViewModifier {
    let span: DailyChartSpan
    /// Whether a scrolled chart opens on its last days instead of its first.
    var opensOnLastDays = false
    /// Where the values end, when the plot goes on above them.
    var top = Double.infinity
    /// False for minutes, which may be parts of one.
    var showsCounts = true
    @ScaledMetric(relativeTo: .caption) private var textScale = 1.0
    @Environment(\.statisticsReportPeriod) private var reportPeriod

    func body(content: Content) -> some View {
        let visibleLength = reportPeriod == nil ? span.visibleLength : nil
        let shownDays = visibleLength == nil ? span.days.count : DailyChartScrolling.visibleDays
        let scaled = content
            .chartXScale(domain: span.domain)
            .chartXAxis {
                AxisMarks(values: DayTicks.days(in: span.days, shown: shownDays, textScale: textScale).map(Double.init)) { value in
                    if let day = value.as(Double.self).map({ Int($0) }) {
                        AxisGridLine()
                        AxisTick()
                        AxisValueLabel(anchor: DayTicks.anchor(of: day, in: span.days)) {
                            DayTicks.label(of: day, in: span.days).foregroundStyle(SemanticColor.secondaryInk)
                        }
                    }
                }
            }
            .chartYAxis { inkYAxisMarks(upTo: top, isCount: showsCounts) }
        if let visibleLength {
            scaled
                .chartScrollableAxes(.horizontal)
                .chartXVisibleDomain(length: visibleLength)
                .chartScrollPosition(initialX: span.opening(onLastDays: opensOnLastDays))
        } else {
            scaled
        }
    }
}

/// The overflow rule for callouts: stay inside the chart sideways, and rise
/// above the plot when there is no room over the selected value.
var calloutOverflow: AnnotationOverflowResolution {
    AnnotationOverflowResolution(x: .fit(to: .chart), y: .disabled)
}
