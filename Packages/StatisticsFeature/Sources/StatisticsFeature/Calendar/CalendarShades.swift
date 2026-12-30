import Foundation

/// How dark the calendar draws a day: five shades, from 0 for no reviews to 4
/// for the busiest days of the year shown.
struct CalendarShades: Equatable {
    static let highest = 4

    /// The number of reviews on each day studied, in order.
    private let counts: [Int]

    init(_ map: CalendarHeatMap) {
        counts = map.cells.map(\.count).filter { $0 > 0 }.sorted()
    }

    /// Study days are split at their quartiles, so a steady learner's days
    /// still differ. Under ten days have no quartiles worth the name and are
    /// measured against the busiest. Days that are all alike are neither light
    /// nor dark.
    func shade(of count: Int) -> Int {
        guard count > 0, let lowest = counts.first, let busiest = counts.last else { return 0 }
        guard lowest < busiest else { return 3 }
        if counts.count < 10 {
            return (count * Self.highest + busiest - 1) / busiest
        }
        // The middle of the days with this same count, so ties share a shade
        // and never push each other to an end.
        let fewer = counts.count { $0 < count }
        let same = counts.count { $0 == count }
        return (2 * fewer + same) * Self.highest / (2 * counts.count) + 1
    }

    /// The numbers of reviews each shade stands for, lightest first, without
    /// the shades no day has.
    var ranges: [ClosedRange<Int>] {
        Dictionary(grouping: Set(counts), by: shade).sorted { $0.key < $1.key }.compactMap { _, counts in
            counts.min().flatMap { lowest in counts.max().map { lowest...$0 } }
        }
    }
}

extension CalendarHeatMap {
    /// The columns where a month starts, with a day of it. A first month that
    /// is cut short gives way to the next when their names would run into each other.
    func monthStarts(calendar: Calendar) -> [Cell] {
        var starts = cells.filter { calendar.component(.day, from: $0.date) == 1 || $0.date == cells.first?.date }
        if starts.count > 1, starts[1].week - starts[0].week < 3 { starts.removeFirst() }
        return starts
    }

    /// The first column of the last half year, on the start of a month so its
    /// name is whole.
    func openingWeek(months: [Cell]) -> Int {
        months.last { $0.week <= weekCount - Self.visibleWeeks }?.week ?? 0
    }

    /// Weeks shown at once, at least, before the map scrolls sideways.
    static let visibleWeeks = 26
}
