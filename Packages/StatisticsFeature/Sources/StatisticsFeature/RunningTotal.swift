import Charts
import SwiftUI

/// The running total of a chart's daily counts, from `start` on.
struct RunningTotal: Equatable {
    struct Point: Equatable {
        let day: Int
        let total: Int
        /// False for a corner of the line: a day without a count of its own.
        let isCounted: Bool
    }

    /// Each day with a count, and the days at which the line has to turn to
    /// stay level where nothing is added.
    let points: [Point]

    init(_ counts: [(day: Int, count: Int)], over days: ClosedRange<Int>, startingAt start: Int = 0) {
        var points: [Point] = []
        var total = start
        func turn(at day: Int) {
            guard days.contains(day), day > points.last?.day ?? days.lowerBound - 1 else { return }
            points.append(Point(day: day, total: total, isCounted: false))
        }
        if counts.first?.day != days.lowerBound { turn(at: days.lowerBound) }
        for (day, count) in counts {
            turn(at: day - 1)
            total += count
            points.append(Point(day: day, total: total, isCounted: true))
        }
        turn(at: days.upperBound)
        self.points = points
    }

    /// The total at the end of `day`.
    func total(on day: Int) -> Int {
        points.last { $0.day <= day }?.total ?? points.first?.total ?? 0
    }
}

/// A line over a faint area, with a dot on the scrubbed value. The values
/// themselves are points only VoiceOver meets: drawn, a month of them is a
/// string of beads.
struct RunningTotalMarks: ChartContent {
    struct Value {
        let x: Double
        let total: Double
        /// What VoiceOver says, or `nil` for a corner of the line.
        var spoken: (label: Text, value: Text)?
    }

    let values: [Value]
    let color: Color
    /// The scrubbed value.
    let selected: Value?

    var body: some ChartContent {
        ForEach(values.indices, id: \.self) { index in
            let value = values[index]
            AreaMark(x: .value("Day", value.x), y: .value("Total", value.total))
                .foregroundStyle(color.opacity(0.1))
                .accessibilityHidden(true)
            LineMark(x: .value("Day", value.x), y: .value("Total", value.total))
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .accessibilityHidden(true)
            if let spoken = value.spoken {
                PointMark(x: .value("Day", value.x), y: .value("Total", value.total))
                    .foregroundStyle(.clear)
                    .accessibilityLabel(spoken.label)
                    .accessibilityValue(spoken.value)
            }
        }
        if let selected {
            PointMark(x: .value("Day", selected.x), y: .value("Total", selected.total))
                .symbol { Circle().fill(color).frame(width: 8, height: 8) }
                .accessibilityHidden(true)
        }
    }
}
