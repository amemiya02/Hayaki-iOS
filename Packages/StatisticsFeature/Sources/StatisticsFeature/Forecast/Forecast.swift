import AnkiProto
import Foundation

public struct DailyCardCount: Identifiable, Equatable, Sendable {
    public let offset: Int
    public let count: Int
    public var id: Int { offset }
}

public struct DueForecast: Equatable, Sendable {
    public let days: [DailyCardCount]
    public let hasBacklog: Bool
    public let dailyLoad: Int
    /// The first and last day of Anki's own graph, which its average is taken over.
    let firstDay: Int
    let lastDay: Int
    public var total: Int { days.reduce(0) { $0 + $1.count } }
    public var tomorrow: Int { days.first { $0.offset == 1 }?.count ?? 0 }
    /// Every card due before today, as one number.
    public var overdue: Int { days.lazy.filter { $0.offset < 0 }.reduce(0) { $0 + $1.count } }
    /// The cards due today and later, by day.
    public var coming: [DailyCardCount] { days.filter { $0.offset >= 0 } }
    /// Anki's average: overdue cards count, and so do the days they were due on.
    public var averagePerDay: Double { Double(total) / Double(max(1, lastDay - firstDay)) }
}

extension StatisticsGraphs {
    /// Cards due in the selected period. A negative offset is an overdue card.
    public func forecast(includeBacklog: Bool = false) -> DueForecast {
        let future = response.futureDue
        let days = future.futureDue.compactMap { offset, count -> DailyCardCount? in
            guard Int(offset) <= period.latestForecastDay, includeBacklog || offset >= 0 else { return nil }
            return DailyCardCount(offset: Int(offset), count: Int(count))
        }.sorted { $0.offset < $1.offset }
        return DueForecast(
            days: days,
            hasBacklog: future.haveBacklog,
            dailyLoad: Int(future.dailyLoad),
            firstDay: includeBacklog ? days.first?.offset ?? 0 : 0,
            lastDay: period == .allTime ? days.last?.offset ?? 0 : period.latestForecastDay
        )
    }
}

/// The one bar that stands for every overdue card. Its real height would press
/// the coming days flat, so above twice the busiest of them it is cut short.
struct OverdueBar: Equatable {
    let count: Int
    let height: Double
    let isCut: Bool

    init(count: Int, busiestDay: Int) {
        self.count = count
        isCut = busiestDay > 0 && count > 2 * busiestDay
        height = isCut ? 1.15 * Double(busiestDay) : Double(count)
    }
}

/// The sentence under Future Due's title. It never claims "about 0 cards a
/// day": a few cards over a long period are given as a total instead. Overdue
/// cards are named apart, and then both numbers add up to the total.
enum ForecastReading: Equatable {
    case noCards
    case total(cards: Int, days: Int)
    case daily(average: Int, days: Int)
    case withOverdue(cards: Int, days: Int, overdue: Int)

    init(_ forecast: DueForecast) {
        let days = max(1, forecast.lastDay)
        self = forecast.overdue > 0
            ? .withOverdue(cards: forecast.total - forecast.overdue, days: days, overdue: forecast.overdue)
            : Self(total: forecast.total, averagePerDay: forecast.averagePerDay, days: days)
    }

    init(total: Int, averagePerDay: Double, days: Int) {
        let average = Int(averagePerDay.rounded())
        self = if total == 0 {
            .noCards
        } else if average == 0 {
            .total(cards: total, days: days)
        } else {
            .daily(average: average, days: days)
        }
    }

    func text(bundle: Bundle = .module, locale: Locale = .current) -> String {
        switch self {
        case .noCards:
            String(
                localized: "No cards due in this period", bundle: bundle, locale: locale,
                comment: "Future Due card reading when nothing is due."
            )
        case .total(let cards, let days):
            String(
                localized: "\(cards) cards due over the next \(days) days", bundle: bundle, locale: locale,
                comment: "Future Due card reading when less than one card is due a day: all the cards due, and the number of days ahead."
            )
        case .daily(let average, let days):
            String(
                localized: "About \(average) cards due per day over the next \(days) days",
                bundle: bundle, locale: locale,
                comment: "Future Due card reading: the average number of cards due each day, and the number of days ahead."
            )
        case .withOverdue(let cards, let days, let overdue):
            (cards == 0 ? Self.noCards : .total(cards: cards, days: days)).text(bundle: bundle, locale: locale)
                + " · " + Self.overdueText(overdue, bundle: bundle, locale: locale)
        }
    }

    static func overdueText(_ count: Int, bundle: Bundle = .module, locale: Locale = .current) -> String {
        String(
            localized: "\(count) overdue", bundle: bundle, locale: locale,
            comment: "Future Due: the number of cards that were due before today, above their bar and in the card's reading."
        )
    }
}
