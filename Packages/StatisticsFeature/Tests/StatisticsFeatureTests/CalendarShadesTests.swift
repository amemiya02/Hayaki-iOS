import CollectionTesting
import Foundation
@testable import StatisticsFeature
import Testing

/// The calendar's shades, and the weeks and years it shows.
@Suite("Calendar shades")
struct CalendarShadesTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func map(_ counts: [Int], year: Int = 2026, from start: (Int, Int) = (1, 1), to end: (Int, Int) = (12, 30)) -> CalendarHeatMap {
        func day(_ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: year, month: month, day: day))! }
        let first = day(start.0, start.1)
        return CalendarHeatMap(
            activity: counts.enumerated().map { index, count in
                CalendarActivityDay(date: calendar.date(byAdding: .day, value: index, to: first)!, count: count)
            },
            year: year, firstWeekday: .sunday, earliest: first, latest: day(end.0, end.1), calendar: calendar
        )
    }

    private func shades(_ counts: [Int]) -> [Int] {
        let shades = CalendarShades(map(counts))
        return counts.map(shades.shade)
    }

    @Test("A steady learner's days still have four shades, a quarter of them each")
    func quartiles() {
        let shades = shades(Array(350..<450))
        #expect(shades == shades.sorted())
        #expect((1...4).map { shade in shades.count { $0 == shade } } == [25, 25, 25, 25])
        // One very busy day no longer makes the rest alike.
        #expect(Set(self.shades(Array(350..<450) + [5000])) == [1, 2, 3, 4])
        #expect(CalendarShades(map([5])).shade(of: 0) == 0)
    }

    @Test("Days with the same count share a shade, and neither end swallows the others")
    func ties() {
        #expect(shades(Array(repeating: 9, count: 11) + [1]) == Array(repeating: 3, count: 11) + [1])
        #expect(shades(Array(repeating: 1, count: 11) + [9]) == Array(repeating: 2, count: 11) + [4])
        #expect(shades(Array(repeating: 20, count: 30)) == Array(repeating: 3, count: 30))
    }

    @Test("A few days are measured against the busiest")
    func fewDays() {
        #expect(shades([7]) == [3])
        #expect(shades([7, 7, 7]) == [3, 3, 3])
        #expect(shades([1, 10]) == [1, 4])
        #expect(shades([3, 5, 12]) == [1, 2, 4])
    }

    @Test("The legend says how many reviews each shade stands for")
    func ranges() {
        #expect(CalendarShades(map(Array(1...100))).ranges == [1...25, 26...50, 51...75, 76...100])
        #expect(CalendarShades(map([4, 4])).ranges == [4...4])
        #expect(CalendarShades(map([])).ranges.isEmpty)
    }

    @Test("The calendar opens at the start of a month, on at least half a year")
    func opening() throws {
        let year = map([])
        let months = year.monthStarts(calendar: calendar)
        #expect(months.map { calendar.component(.month, from: $0.date) } == Array(1...12))
        let opening = year.openingWeek(months: months)
        #expect(months.contains { $0.week == opening })
        #expect(year.weekCount - opening >= 26 && year.weekCount - opening <= 31)
        // Half a year or less is shown whole.
        let spring = map([], to: (5, 20))
        #expect(spring.openingWeek(months: spring.monthStarts(calendar: calendar)) == 0)
    }

    @Test("A month cut short at the start is left unnamed when the next one is too near")
    func firstMonth() {
        let late = map([], from: (3, 20)).monthStarts(calendar: calendar)
        #expect(late.first.map { calendar.component(.month, from: $0.date) } == 4)
        let early = map([], from: (3, 2)).monthStarts(calendar: calendar)
        #expect(early.first.map { calendar.component(.month, from: $0.date) } == 3)
        // Nothing follows it, so it keeps its name.
        #expect(map([], from: (12, 30)).monthStarts(calendar: calendar).count == 1)
    }

    @MainActor
    @Test("The calendar shows the year's reviews when the chosen month has none, and starts at the first year studied")
    func firstStudyDate() async throws {
        try await withTemporaryCollection { store in
            let model = StatisticsModel(store: store)
            await model.refresh()
            #expect(try #require(model.graphs).firstStudyDate() == nil)

            let cards = try await store.addBasicNotes(count: 1, toDeck: store.addDeck(named: "Spanish"))
            try await store.makeReviewCardsDueToday(cards, intervalDays: 40)
            try await store.review(cards[0], rating: .good, daysAgo: 60)
            await model.refresh()
            let month = try #require(model.graphs)
            #expect(month.period == .month && month.reviewDays.isEmpty)
            let expected = try #require(Calendar.statisticsCalendar.date(byAdding: .day, value: -60, to: month.studyDate))
            #expect(month.firstStudyDate() == expected)
            #expect(month.displaying(.allTime).firstStudyDate() == expected)
        }
    }
}
