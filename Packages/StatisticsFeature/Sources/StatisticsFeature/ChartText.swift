import Charts
import HayakiAppearance
import SwiftUI

/// The text of a chart in secondary ink. The system draws it in a grey that is
/// only 3.4:1 on a card, and takes no other colour from the chart around it.
extension View {
    /// Both axes as the system draws them, with their numbers in ink.
    func inkChartAxes() -> some View {
        chartXAxis {
            AxisMarks {
                AxisGridLine()
                AxisTick()
                AxisValueLabel().foregroundStyle(SemanticColor.secondaryInk)
            }
        }
        .chartYAxis { inkYAxisMarks() }
    }
}

/// Like the system's own, a vertical axis has no ticks: they would run into
/// its numbers. One that counts cards or reviews never names half of one.
///
/// - Parameter top: Where the values end, when the plot goes on above them.
@AxisContentBuilder
func inkYAxisMarks(upTo top: Double = .infinity, isCount: Bool = true) -> some AxisContent {
    AxisMarks { value in
        if let number = value.as(Double.self), number <= top, !isCount || number == number.rounded() {
            AxisGridLine()
            if isCount {
                // Between lines at halves, the system would name 1 as "1.0".
                AxisValueLabel(format: FloatingPointFormatStyle<Double>.number).foregroundStyle(SemanticColor.secondaryInk)
            } else {
                AxisValueLabel().foregroundStyle(SemanticColor.secondaryInk)
            }
        }
    }
}

/// A horizontal axis with whole numbers at `ticks`.
@AxisContentBuilder
func inkXAxisMarks(at ticks: [Int]) -> some AxisContent {
    AxisMarks(values: ticks.map(Double.init)) {
        AxisGridLine()
        AxisTick()
        AxisValueLabel(format: FloatingPointFormatStyle<Double>.number).foregroundStyle(SemanticColor.secondaryInk)
    }
}

/// Up to six round whole numbers in a range, for charts of days or percent,
/// where the system would name fractions when the range is short.
func wholeTicks(in range: ClosedRange<Int>) -> [Int] {
    let length = range.upperBound - range.lowerBound
    var magnitude = 1
    while length / magnitude > 50 { magnitude *= 10 }
    let step = magnitude * ([1, 2, 5].first { length / (magnitude * $0) <= 5 } ?? 10)
    return Array(stride(from: (range.lowerBound + step - 1) / step * step, through: range.upperBound, by: step))
}

/// The days named under a chart of days.
enum DayTicks {
    private static let steps = [1, 2, 7, 14, 30, 90, 180, 365, 730, 1825, 3650]

    /// The first day when it is in the past, today, and round numbers of days
    /// as far apart as their labels need.
    ///
    /// - Parameter shown: The days on screen at once.
    static func days(in range: ClosedRange<Int>, shown: Int, textScale: Double = 1) -> [Int] {
        let room = Double(shown) * textScale
        let step = steps.first { Double($0) >= room / 6.4 } ?? steps[steps.count - 1]
        // "30 days ago" starts at the first day, and "Today" ends at the last.
        // A number starts at its day.
        let past = stride(from: -step, to: range.lowerBound, by: -step).reversed().filter {
            Double($0 - range.lowerBound) > room / 4 && Double(-$0) > room / 8
        }
        let future = stride(from: step, through: range.upperBound, by: step).filter {
            Double(range.upperBound - $0) > room / 12
        }
        return (range.lowerBound < 0 ? [range.lowerBound] : []) + past + [0] + future
    }

    static func label(of day: Int, in range: ClosedRange<Int>) -> Text {
        if day == 0 || day == range.lowerBound { return relativeDay(day) }
        return Text(verbatim: day < 0 ? "\u{2212}" + (-day).formatted() : day.formatted())
    }

    /// Labels start at their day, except for the last, which stays inside the chart.
    static func anchor(of day: Int, in range: ClosedRange<Int>) -> UnitPoint {
        day == 0 && range.lowerBound < 0 ? .topTrailing : .topLeading
    }
}

/// What each colour of a chart stands for: a dot and a name, on as few lines
/// as they fit.
struct InkChartLegend: View {
    let entries: [(title: String, color: Color)]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            rows(of: entries.count)
            rows(of: 3)
            rows(of: 2)
            rows(of: 1)
        }
        .font(.caption)
        .foregroundStyle(SemanticColor.secondaryInk)
    }

    private func rows(of count: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(stride(from: 0, to: entries.count, by: max(count, 1))), id: \.self) { start in
                HStack(spacing: 8) {
                    ForEach(start..<min(start + max(count, 1), entries.count), id: \.self) { index in
                        HStack(spacing: 4) {
                            Circle().fill(entries[index].color).frame(width: 8, height: 8)
                            Text(verbatim: entries[index].title)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .fixedSize()
    }
}
