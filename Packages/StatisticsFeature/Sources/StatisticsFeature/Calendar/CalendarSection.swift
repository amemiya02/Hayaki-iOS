import Charts
import HayakiAppearance
import SwiftUI

/// A year of review activity as a Swift Charts heat map: a column per week,
/// a row per weekday, shaded in neutral ink by the number of reviews.
struct CalendarSection: View {
    let graphs: StatisticsGraphs
    @Environment(\.statisticsReportPeriod) private var reportPeriod
    @Environment(\.locale) private var locale
    /// Chosen in More → General.
    let firstWeekday: StatisticsWeekday
    @State private var selectedYear: Int?
    @State private var selectedWeek: Double?
    @State private var selectedRow: Double?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var calendar: Calendar {
        var calendar = Calendar.statisticsCalendar
        calendar.locale = locale
        return calendar
    }

    var body: some View {
        let firstDate = graphs.firstStudyDate(calendar: calendar)
        let hasActivity = firstDate != nil
        let latestYear = calendar.component(.year, from: graphs.studyDate)
        // From the first year with reviews, so the stepper never leads to an empty one.
        let years = min(calendar.component(.year, from: firstDate ?? graphs.studyDate), latestYear)...latestYear
        let year = min(max(selectedYear ?? latestYear, years.lowerBound), latestYear)
        let yearText = year.formatted(.number.grouping(.never))
        let map = graphs.calendarHeatMap(year: year, firstWeekday: firstWeekday, calendar: calendar)
        Section {
            if reportPeriod != nil {
                Text(verbatim: yearText).monospacedDigit()
            }
            if hasActivity {
                VStack(alignment: .trailing, spacing: 8) {
                    heatMap(map)
                    CalendarLegend(shades: CalendarShades(map))
                }
            } else {
                Text("There are no reviews in this period.", bundle: .module)
                    .foregroundStyle(SemanticColor.secondaryInk)
            }
        } header: {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
            layout {
                StatisticsCardHeader(
                    title: Text("Calendar", bundle: .module),
                    reading: hasActivity ? Text(
                        "You studied on \(map.daysStudied) days in \(Text(verbatim: yearText))",
                        bundle: .module,
                        comment: "Calendar card reading: the number of days with reviews in the year shown, e.g. \"You studied on 120 days in 2026\"."
                    ) : nil
                )
                if reportPeriod == nil, years.count > 1 {
                    yearStepper(year, in: years)
                }
            }
        }
        .onChange(of: year) { clearSelection() }
        .onChange(of: graphs.period) { clearSelection() }
        .onChange(of: firstWeekday) { clearSelection() }
    }

    private func yearStepper(_ year: Int, in years: ClosedRange<Int>) -> some View {
        HStack(spacing: 0) {
            Button {
                selectedYear = year - 1
            } label: {
                Image(systemName: "chevron.left")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel(Text("Previous Year", bundle: .module))
            .disabled(year == years.lowerBound)
            Text(year, format: .number.grouping(.never))
                .monospacedDigit()
            Button {
                selectedYear = year + 1
            } label: {
                Image(systemName: "chevron.right")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel(Text("Next Year", bundle: .module))
            .disabled(year == years.upperBound)
        }
        .font(.subheadline)
        .buttonStyle(.borderless)
        // 44 points to tap, without pushing the title down or the arrows in from the edge.
        .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 0 : -11)
        .padding(.horizontal, -14)
    }

    private func clearSelection() {
        selectedWeek = nil
        selectedRow = nil
    }

    private func selectedCell(in map: CalendarHeatMap) -> CalendarHeatMap.Cell? {
        guard let selectedWeek, let selectedRow else { return nil }
        return map.cell(week: Int(selectedWeek.rounded(.down)), weekday: 6 - Int(selectedRow.rounded(.down)))
    }

    private func heatMap(_ map: CalendarHeatMap) -> some View {
        let exporting = reportPeriod != nil
        let weeks = max(map.weekCount, 1)
        let shades = CalendarShades(map)
        let selected = exporting ? nil : selectedCell(in: map)
        let monthStarts = map.monthStarts(calendar: calendar)
        let openingWeek = exporting ? 0 : map.openingWeek(months: monthStarts)
        let chart = Chart {
            ForEach(map.cells) { cell in
                cellMark(cell, inset: 0.1)
                    .foregroundStyle(CalendarShades.fill(shades.shade(of: cell.count)))
                    .accessibilityLabel(Text(cell.date, format: .dateTime.weekday(.wide).month(.wide).day().year()))
                    .accessibilityValue(reviewCount(cell.count))
            }
            if let selected {
                cellMark(selected, inset: 0)
                    .foregroundStyle(Color.primary.opacity(0.35))
                    .accessibilityHidden(true)
                    .annotation(position: .top, spacing: 4, overflowResolution: calloutOverflow) {
                        ChartCallout(
                            title: Text(selected.date, format: .dateTime.weekday(.wide).month(.abbreviated).day()),
                            value: reviewCount(selected.count)
                        )
                    }
            }
        }
        .chartXScale(domain: 0...Double(weeks))
        .chartYScale(domain: 0...7)
        .chartXAxis {
            AxisMarks(values: monthStarts.map { Double($0.week) }) { value in
                if let week = value.as(Double.self),
                   let start = monthStarts.first(where: { Double($0.week) == week }) {
                    AxisValueLabel(anchor: .topLeading) {
                        Text(start.date, format: .dateTime.month(.abbreviated))
                            .foregroundStyle(SemanticColor.secondaryInk)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: (0..<7).map { 6.5 - Double($0) }) { value in
                if let position = value.as(Double.self) {
                    AxisValueLabel {
                        Text(calendar.shortWeekdaySymbols[(firstWeekday.rawValue - 1 + Int(6.5 - position)) % 7])
                            .foregroundStyle(SemanticColor.secondaryInk)
                    }
                }
            }
        }
        .chartLegend(.hidden)
        .frame(height: exporting ? 90 : 160)

        return Group {
            if openingWeek == 0 {
                chart
            } else {
                chart
                    .chartScrollableAxes(.horizontal)
                    .chartXVisibleDomain(length: Double(weeks - openingWeek))
                    .chartScrollPosition(initialX: Double(openingWeek))
            }
        }
        .chartXSelection(value: $selectedWeek)
        .chartYSelection(value: $selectedRow)
    }

    private func cellMark(_ cell: CalendarHeatMap.Cell, inset: Double) -> RectangleMark {
        RectangleMark(
            xStart: .value("Week", Double(cell.week) + inset),
            xEnd: .value("Week", Double(cell.week + 1) - inset),
            yStart: .value("Weekday", Double(6 - cell.weekday) + inset),
            yEnd: .value("Weekday", Double(7 - cell.weekday) - inset)
        )
    }

    private func reviewCount(_ count: Int) -> Text {
        Text("\(count) reviews", bundle: .module)
    }
}

extension CalendarShades {
    /// Days without reviews use the system's faint fill; others are neutral
    /// ink, darker with more reviews (the accent never colours a count).
    static func fill(_ shade: Int) -> AnyShapeStyle {
        shade == 0
            ? AnyShapeStyle(.fill.tertiary)
            : AnyShapeStyle(Color.primary.opacity([0.22, 0.42, 0.66, 0.92][shade - 1]))
    }
}

/// What the calendar's shades stand for, from fewer reviews to more.
private struct CalendarLegend: View {
    let shades: CalendarShades
    @ScaledMetric(relativeTo: .caption) private var side = 10.0

    var body: some View {
        HStack(spacing: 4) {
            Text("Less", bundle: .module, comment: "Calendar in Statistics: beside the lightest shade, for days with few reviews.")
            ForEach(0...CalendarShades.highest, id: \.self) { shade in
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(CalendarShades.fill(shade))
                    .frame(width: side, height: side)
            }
            Text("More", bundle: .module, comment: "Calendar in Statistics: beside the darkest shade, for days with many reviews.")
        }
        .font(.caption)
        .foregroundStyle(SemanticColor.secondaryInk)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Reviews", bundle: .module))
        .accessibilityValue(Text(verbatim: shades.ranges.map { range in
            range.count == 1
                ? range.lowerBound.formatted() : "\(range.lowerBound.formatted())–\(range.upperBound.formatted())"
        }.formatted(.list(type: .and, width: .narrow))))
    }
}
