import Foundation
@testable import StatisticsFeature
import Testing

/// What Stats says about numbers: they agree with their words ("1 day",
/// "2 days"), and a small one is never "about 0".
@Suite("Statistics copy")
struct StatisticsCopyTests {
    private func bundle(_ language: String) throws -> Bundle {
        let url = try #require(Bundle.module.url(forResource: language, withExtension: "lproj"))
        return try #require(Bundle(url: url))
    }

    @Test(
        "A number of days takes the plural form its number needs",
        arguments: [
            ("en", 1, "1 day", "Half of these cards are at 1 day or less", "About 3 cards due per day over the next 1 day"),
            ("en", 2, "2 days", "Half of these cards are at 2 days or less", "About 3 cards due per day over the next 2 days"),
            ("zh-Hans", 1, "1 天", "一半卡片不超过 1 天", "未来 1 天平均每天约 3 张到期"),
            ("ja", 2, "2 日", "半数のカードが2日以下", "今後2日間、1日あたり約3枚が期日"),
        ]
    )
    func dayCounts(language: String, days: Int, count: String, median: String, forecast: String) throws {
        let bundle = try bundle(language)
        let locale = Locale(identifier: language)

        #expect(String(localized: "\(days) days", bundle: bundle, locale: locale) == count)
        #expect(String(localized: "Half of these cards are at \(days) days or less", bundle: bundle, locale: locale) == median)
        #expect(ForecastReading.daily(average: 3, days: days).text(bundle: bundle, locale: locale) == forecast)
    }

    @Test(
        "Future Due says No cards when nothing is due, and gives the total when a day has less than one",
        arguments: [
            ("en", "No cards due in this period", "3 cards due over the next 365 days", "1 card due over the next 30 days"),
            ("zh-Hans", "此时段内没有到期卡片", "未来 365 天共 3 张到期", "未来 30 天共 1 张到期"),
            ("ja", "この期間に復習予定のカードはありません", "今後365日間に3枚が期日", "今後30日間に1枚が期日"),
        ]
    )
    func smallForecasts(language: String, none: String, few: String, one: String) throws {
        let bundle = try bundle(language)
        let locale = Locale(identifier: language)
        func text(total: Int, days: Int) -> String {
            ForecastReading(total: total, averagePerDay: Double(total) / Double(days), days: days)
                .text(bundle: bundle, locale: locale)
        }
        #expect(text(total: 0, days: 30) == none)
        #expect(text(total: 3, days: 365) == few)
        #expect(text(total: 1, days: 30) == one)
    }

    @Test("A day's average of one card or more is given per day")
    func dailyForecast() {
        #expect(ForecastReading(total: 128, averagePerDay: 4.3, days: 30) == .daily(average: 4, days: 30))
        #expect(ForecastReading(total: 15, averagePerDay: 0.5, days: 30) == .daily(average: 1, days: 30))
        #expect(ForecastReading(total: 14, averagePerDay: 0.47, days: 30) == .total(cards: 14, days: 30))
    }

    @Test("An average of one card a day is one card, not one cards", arguments: [
        ("en", 1, "About 1 card due per day over the next 30 days"),
        ("en", 1200, "About 1,200 cards due per day over the next 30 days"),
        ("zh-Hans", 1, "未来 30 天平均每天约 1 张到期"),
        ("ja", 1, "今後30日間、1日あたり約1枚が期日"),
    ])
    func dailyAverage(language: String, average: Int, text: String) throws {
        let bundle = try bundle(language)
        let locale = Locale(identifier: language)
        #expect(ForecastReading.daily(average: average, days: 30).text(bundle: bundle, locale: locale) == text)
    }

    @Test("Days studied reads as days out of the last 30", arguments: [
        ("en", "18 of 30", "Days studied"), ("zh-Hans", "18/30 天", "学习天数"), ("ja", "18/30日", "学習日数"),
    ])
    func daysStudied(language: String, text: String, label: String) throws {
        let bundle = try bundle(language)
        let locale = Locale(identifier: language)
        #expect(DaysStudied(days: 18).text(bundle: bundle, locale: locale) == text)
        #expect(String(localized: "Days studied", bundle: bundle, locale: locale) == label)
    }
}
