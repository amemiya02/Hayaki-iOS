import Charts
import HayakiAppearance
import SwiftUI

struct HourlySection: View {
    let graphs: StatisticsGraphs
    @Environment(\.statisticsReportPeriod) private var reportPeriod
    private var displayedPeriod: StatisticsPeriod { reportPeriod ?? graphs.period }
    private var hours: [HourlyReviews] { graphs.displaying(displayedPeriod).hourlyReviews }
    /// Shared by both plots.
    @State private var position: Double?
    @ScaledMetric(relativeTo: .caption) private var digitWidth = 7.5
    private var selected: HourlyReviews? {
        position.flatMap { position in hours.first { $0.hour == Int(position.rounded()) } }
    }

    var body: some View {
        Section {
            if hours.contains(where: { $0.count > 0 }) {
                VStack(alignment: .leading, spacing: 8) {
                    // The bars below say both numbers.
                    plot(Text("Correct", bundle: .module), height: 56) { correctChart }
                        .accessibilityHidden(true)
                    plot(Text("Reviews", bundle: .module), height: 140) { reviewsChart }
                }
            } else {
                Text("There are no reviews in this period.", bundle: .module)
                    .foregroundStyle(SemanticColor.secondaryInk)
            }
        } header: {
            StatisticsCardHeader(title: Text("Hourly Breakdown", bundle: .module), reading: reading)
        }
        .onChange(of: graphs.period) { position = nil }
    }

    /// The hour with the most reviews.
    private var reading: Text? {
        guard let busiest = hours.max(by: { $0.count < $1.count }), busiest.count > 0 else { return nil }
        return Text(
            "You review most around \(hourLabel(busiest.hour))",
            bundle: .module,
            comment: "Hourly Breakdown card reading: the hour of the day with the most reviews, e.g. \"9 PM\"."
        )
    }

    private func plot(_ name: Text, height: CGFloat, @ViewBuilder chart: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            name
                .font(.caption)
                .foregroundStyle(SemanticColor.secondaryInk)
            chart()
                .chartXScale(domain: -0.5...23.5)
                .chartXSelection(value: $position)
                .frame(height: height)
        }
    }

    /// The share of correct reviews: a point for every hour with reviews,
    /// hollow for a few of them, and a line that stops where there are none.
    private var correctChart: some View {
        Chart {
            ForEach(hours) { hour in
                if let rate = hour.successRate {
                    LineMark(
                        x: .value("Hour", Double(hour.hour)),
                        y: .value("Correct", rate),
                        series: .value("Hours", hours.prefix(hour.hour).count { $0.count == 0 })
                    )
                    .foregroundStyle(SemanticColor.good.color)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
            }
            ForEach(hours) { hour in
                if let rate = hour.successRate {
                    PointMark(x: .value("Hour", Double(hour.hour)), y: .value("Correct", rate))
                        .symbol { CorrectPoint(isHollow: hour.count < HourlyReviews.fewReviews) }
                }
            }
            if let selected {
                RuleMark(x: .value("Hour", selected.hour))
                    .foregroundStyle(.secondary)
                    .annotation(position: .top, spacing: 4, overflowResolution: calloutOverflow) {
                        callout(selected)
                    }
            }
        }
        // Room for a whole point at 0 and at 100%.
        .chartYScale(domain: 0...1, range: .plotDimension(padding: 4))
        .chartXAxis { AxisMarks(values: Self.namedHours) { AxisGridLine() } }
        .chartYAxis {
            AxisMarks(values: [0, 0.5, 1]) { value in
                AxisGridLine()
                if let rate = value.as(Double.self) {
                    AxisValueLabel { valueLabel(Text(rate, format: .percent)) }
                }
            }
        }
    }

    private var reviewsChart: some View {
        Chart {
            ForEach(hours) { hour in
                RectangleMark(
                    xStart: .value("Hour", Double(hour.hour) - 0.4),
                    xEnd: .value("Hour", Double(hour.hour) + 0.4),
                    yStart: .value("Reviews", 0),
                    yEnd: .value("Reviews", hour.count)
                )
                // Neutral: the accent never colours a count.
                .foregroundStyle(.secondary)
                .accessibilityLabel(hourLabel(hour.hour))
                .accessibilityValue(value(for: hour))
            }
            if let selected {
                RuleMark(x: .value("Hour", selected.hour))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .chartXAxis {
            AxisMarks(values: Self.namedHours) { value in
                AxisGridLine()
                AxisTick()
                if let hour = value.as(Int.self) {
                    AxisValueLabel { hourLabel(hour).foregroundStyle(SemanticColor.secondaryInk) }
                }
            }
        }
        .chartYAxis {
            AxisMarks { value in
                if let count = value.as(Double.self), count == count.rounded() {
                    AxisGridLine()
                    AxisValueLabel { valueLabel(Text(Int(count), format: .number)) }
                }
            }
        }
    }

    private static let namedHours = [0, 6, 12, 18]

    /// Labels as wide in one plot as in the other, or the hours would not line up.
    private func valueLabel(_ text: Text) -> some View {
        // "100%", or the number the axis may end at above the busiest hour.
        let busiest = hours.map(\.count).max() ?? 0
        let longest = max(5, (busiest * 3 / 2).formatted().count)
        return text
            .foregroundStyle(SemanticColor.secondaryInk)
            .fixedSize()
            .frame(width: digitWidth * CGFloat(longest), alignment: .leading)
    }

    private func callout(_ hour: HourlyReviews) -> some View {
        ChartCallout(
            title: hourLabel(hour.hour),
            value: Text("\(hour.count) reviews", bundle: .module),
            details: hour.successRate.map { rate in
                [(Text("Correct", bundle: .module), Text(rate, format: .percent.precision(.fractionLength(1))))]
            } ?? []
        )
    }

    private func hourLabel(_ hour: Int) -> Text {
        let calendar = Calendar.statisticsCalendar
        let day = calendar.startOfDay(for: .now)
        let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
        return Text(date, format: .dateTime.hour(.defaultDigits(amPM: .abbreviated)))
    }

    private func value(for hour: HourlyReviews) -> Text {
        if let rate = hour.successRate {
            Text("\(hour.correct, format: .number) of \(hour.count, format: .number) correct (\(rate, format: .percent.precision(.fractionLength(1))))", bundle: .module)
        } else {
            Text("No reviews", bundle: .module)
        }
    }
}

private struct CorrectPoint: View {
    let isHollow: Bool
    @Environment(\.hayakiTheme) private var theme

    var body: some View {
        Circle()
            .fill(isHollow ? theme.surface : SemanticColor.good.color)
            .overlay { Circle().strokeBorder(SemanticColor.good.color, lineWidth: 1.5) }
            .frame(width: isHollow ? 6 : 5, height: isHollow ? 6 : 5)
    }
}
