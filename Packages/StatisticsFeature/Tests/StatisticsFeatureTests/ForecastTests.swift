import CollectionStore
import CollectionTesting
import Foundation
@testable import StatisticsFeature
import Testing

/// Future Due: overdue cards apart from the coming days, and Anki's own numbers unchanged.
@MainActor
@Suite("Future Due")
struct ForecastTests {
    @Test("Splitting off the overdue cards leaves Total, Due Tomorrow, Daily Load and the average as Anki has them")
    func numbersStayAnkis() async throws {
        try await withTemporaryCollection { store in
            let cards = try await store.addBasicNotes(count: 9, toDeck: store.addDeck(named: "Spanish"))
            try await store.makeOverdue(byDays: 2, [cards[0]])
            try await store.makeOverdue(byDays: 40, Array(cards[1...3]))
            try await store.makeDue(inDays: 1, Array(cards[4...5]))
            try await store.makeDue(inDays: 7, [cards[6]])
            try await store.makeDue(inDays: 60, Array(cards[7...8]))

            let model = StatisticsModel(store: store)
            for (period, total, lastDay) in [(StatisticsPeriod.month, 7, 31), (.threeMonths, 9, 90), (.year, 9, 365), (.allTime, 9, 60)] {
                model.period = period
                await model.refresh()
                let graphs = try #require(model.graphs)
                let engine = graphs.response.futureDue
                let forecast = graphs.forecast(includeBacklog: true)
                #expect(forecast.overdue == 4)
                #expect(forecast.coming.reduce(0) { $0 + $1.count } + forecast.overdue == forecast.total)
                #expect(forecast.coming.allSatisfy { $0.offset >= 0 })
                #expect(forecast.total == total)
                #expect(forecast.tomorrow == Int(try #require(engine.futureDue[1])))
                #expect(forecast.dailyLoad == Int(engine.dailyLoad))
                // Anki divides by the days from the oldest overdue card on.
                #expect(forecast.averagePerDay == Double(total) / Double(lastDay + 40))

                let withoutBacklog = graphs.forecast()
                #expect(withoutBacklog.overdue == 0)
                #expect(withoutBacklog.total == total - 4)
                #expect(withoutBacklog.averagePerDay == Double(total - 4) / Double(lastDay))
            }
        }
    }

    @Test("The reading gives the coming and the overdue cards apart, as two numbers", arguments: [
        ("en", "465 cards due over the next 31 days · 5,460 overdue", "1 card due over the next 31 days · 1 overdue",
         "No cards due in this period · 3 overdue"),
        ("zh-Hans", "未来 31 天共 465 张到期 · 逾期 5,460 张", "未来 31 天共 1 张到期 · 逾期 1 张", "此时段内没有到期卡片 · 逾期 3 张"),
        ("ja", "今後31日間に465枚が期日 · 期限超過5,460枚", "今後31日間に1枚が期日 · 期限超過1枚",
         "この期間に復習予定のカードはありません · 期限超過3枚"),
    ])
    func reading(language: String, many: String, one: String, none: String) throws {
        let bundle = try #require(Bundle.module.url(forResource: language, withExtension: "lproj").flatMap(Bundle.init(url:)))
        func text(coming: Int, overdue: Int) -> String {
            ForecastReading(forecast(coming: coming, overdue: overdue)).text(bundle: bundle, locale: Locale(identifier: language))
        }
        #expect(text(coming: 465, overdue: 5460) == many)
        #expect(text(coming: 1, overdue: 1) == one)
        #expect(text(coming: 0, overdue: 3) == none)
    }

    @Test("Without overdue cards the reading is the average of a day")
    func readingWithoutOverdue() {
        #expect(ForecastReading(forecast(coming: 310, overdue: 0)) == .daily(average: 10, days: 31))
        #expect(ForecastReading(forecast(coming: 3, overdue: 0)) == .total(cards: 3, days: 31))
    }

    private func forecast(coming: Int, overdue: Int) -> DueForecast {
        DueForecast(
            days: [DailyCardCount(offset: -300, count: overdue), DailyCardCount(offset: 1, count: coming)].filter { $0.count > 0 },
            hasBacklog: overdue > 0, dailyLoad: 0, firstDay: 0, lastDay: 31
        )
    }

    @Test("The Overdue bar keeps its height up to twice the busiest day, and is cut just above that day beyond it")
    func overdueBar() {
        #expect(OverdueBar(count: 200, busiestDay: 100) == OverdueBar(count: 200, busiestDay: 0))
        #expect(!OverdueBar(count: 200, busiestDay: 100).isCut)
        let cut = OverdueBar(count: 201, busiestDay: 100)
        #expect(cut.isCut)
        #expect(cut.count == 201)
        #expect(cut.height > 100 && cut.height < 120)
        // Nothing else to keep readable.
        #expect(!OverdueBar(count: 5000, busiestDay: 0).isCut)
    }

    @Test("The chart opens with the Overdue bar and today in view, whatever the period", arguments: [31, 90, 365, 2000])
    func opening(lastDay: Int) throws {
        let span = DailyChartSpan(days: 0...lastDay, hasOverdue: true)
        let start = span.opening(onLastDays: false)
        let end = start + (span.visibleLength ?? span.domain.upperBound - start)
        let bar = try #require(span.overduePosition)
        #expect(start < bar - 0.4)
        #expect(end > Double(min(lastDay, 90)))
        // The bar is no day, so a chart that fits without it still fits.
        #expect((span.visibleLength == nil) == (lastDay <= 90))
        #expect(span.selection(at: bar) == .overdue)
        #expect(span.selection(at: -0.4) == .day(0))
        #expect(span.selection(at: 3.4) == .day(3))
        #expect(span.selection(at: Double(lastDay) + 0.5) == .day(lastDay))
    }

    @Test("Without overdue cards the axis starts at today")
    func noOverdue() {
        let span = DailyChartSpan(days: 0...31)
        #expect(span.domain == -0.5...31.5)
        #expect(span.selection(at: -0.5) == .day(0))
    }

    @Test("A running total starts from the overdue cards and stays level on days without any")
    func runningTotal() {
        let total = RunningTotal([(day: 1, count: 2), (day: 7, count: 3)], over: 0...31, startingAt: 10)
        #expect(total.points.map(\.day) == [0, 1, 6, 7, 31])
        #expect(total.points.map(\.total) == [10, 12, 12, 15, 15])
        #expect(total.points.filter(\.isCounted).map(\.day) == [1, 7])
        #expect([0, 1, 4, 7, 20].map(total.total) == [10, 12, 12, 15, 15])
        #expect(RunningTotal([], over: 0...31, startingAt: 4).points.map(\.total) == [4, 4])
    }
}
