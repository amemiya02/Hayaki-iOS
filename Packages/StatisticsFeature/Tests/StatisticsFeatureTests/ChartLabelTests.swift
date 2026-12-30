import Foundation
@testable import StatisticsFeature
import Testing

/// What the charts name: the ends of their days, whole numbers, and only the kinds that have reviews.
@Suite("Chart labels")
struct ChartLabelTests {
    @Test("Days are named at both ends of the past and at round numbers between, with room for each name")
    func dayTicks() {
        #expect(DayTicks.days(in: -30...0, shown: 31) == [-30, -21, -14, -7, 0])
        #expect(DayTicks.days(in: -31...1, shown: 33) == [-31, -21, -14, -7, 0])
        #expect(DayTicks.days(in: -89...0, shown: 90) == [-89, -60, -30, 0])
        #expect(DayTicks.days(in: 0...31, shown: 32) == [0, 7, 14, 21, 28])
        // A number starts at its day, so the last day has no room for one.
        #expect(DayTicks.days(in: 0...90, shown: 91) == [0, 30, 60])
        // Scrolled, a year keeps months; the report shows all of it at once.
        #expect(DayTicks.days(in: 0...365, shown: 92) == Array(stride(from: 0, through: 330, by: 30)))
        #expect(DayTicks.days(in: 0...365, shown: 366) == [0, 90, 180, 270])
        #expect(DayTicks.days(in: 0...0, shown: 1) == [0])
        #expect(DayTicks.days(in: -3...0, shown: 4) == [-3, -1, 0])
        // Larger text needs more room.
        #expect(DayTicks.days(in: -30...0, shown: 31, textScale: 2.7) == [-30, 0])
        #expect(DayTicks.days(in: 0...31, shown: 32, textScale: 2.7) == [0, 14])
    }

    @Test("A short range of values is named in whole numbers")
    func wholeNumbers() {
        #expect(wholeTicks(in: 250...250) == [250])
        #expect(wholeTicks(in: 249...251) == [249, 250, 251])
        #expect(wholeTicks(in: 0...100) == [0, 20, 40, 60, 80, 100])
        #expect(wholeTicks(in: 1...384) == [100, 200, 300])
        #expect(wholeTicks(in: 130...265) == [150, 200, 250])
        #expect(wholeTicks(in: 1...7300) == [2000, 4000, 6000])
    }

    @Test("Only a single value takes the chart away, not a range that happens to show one bar")
    func onlyValue() {
        let single = CardDistribution(kind: .ease, counts: [250: 15_002, 260: 0])
        #expect(single.onlyValue == 250)
        // The middle half of these cards is at 250%, and two are not.
        let spread = CardDistribution(kind: .ease, counts: [130: 1, 250: 50, 265: 1])
        #expect(spread.percentageQuantile(0.25) == spread.percentageQuantile(0.75))
        #expect(spread.onlyValue == nil)
        #expect(CardDistribution(kind: .ease, counts: [:]).onlyValue == nil)
    }

    @Test("One value is named in words that fit the chart", arguments: [
        ("en", CardDistribution.Kind.ease, "All 15,002 cards have an ease of 250%", "The only card has an ease of 250%"),
        ("en", .intervals, "All 15,002 cards have an interval of 250 days", "The only card has an interval of 250 days"),
        ("en", .stability, "All 15,002 cards have a stability of 250 days", "The only card has a stability of 250 days"),
        ("zh-Hans", .ease, "全部 15,002 张卡片的简易度都是 250%", "全部 1 张卡片的简易度都是 250%"),
        ("zh-Hans", .intervals, "全部 15,002 张卡片的间隔都是 250 天", "全部 1 张卡片的间隔都是 250 天"),
        ("ja", .difficulty, "15,002枚すべての難易度が250%", "1枚すべての難易度が250%"),
        ("ja", .retrievability, "15,002枚すべての想起可能性が250%", "1枚すべての想起可能性が250%"),
    ])
    func onlyValueText(language: String, kind: CardDistribution.Kind, many: String, one: String) throws {
        let bundle = try #require(Bundle.module.url(forResource: language, withExtension: "lproj").flatMap(Bundle.init(url:)))
        let locale = Locale(identifier: language)
        #expect(kind.text(cards: 15_002, all: 250, bundle: bundle, locale: locale) == many)
        #expect(kind.text(cards: 1, all: 250, bundle: bundle, locale: locale) == one)
    }

    @Test("A legend leaves out the kinds without reviews and keeps the order of the bars")
    func legend() {
        func entry(_ kind: StatisticsReviewKind, _ count: Int, _ milliseconds: Int) -> ReviewDay.Entry {
            ReviewDay.Entry(kind: kind, count: count, milliseconds: milliseconds)
        }
        let days = [
            ReviewDay(offset: -1, entries: [entry(.learning, 0, 0), entry(.young, 4, 9), entry(.mature, 1, 0)]),
            ReviewDay(offset: 0, entries: [entry(.learning, 2, 5), entry(.relearning, 0, 0), entry(.filtered, 0, 0)]),
        ]
        #expect(days.kinds { $0.count } == [.learning, .young, .mature])
        #expect(days.kinds { $0.milliseconds } == [.learning, .young])
    }
}
