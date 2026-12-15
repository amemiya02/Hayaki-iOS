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
    public var total: Int { days.reduce(0) { $0 + $1.count } }
    public var tomorrow: Int { days.first { $0.offset == 1 }?.count ?? 0 }
}

extension StatisticsGraphs {
    /// Cards due in the selected period. A negative offset is an overdue card.
    public func forecast(includeBacklog: Bool = false) -> DueForecast {
        let future = response.futureDue
        let days = future.futureDue.compactMap { offset, count -> DailyCardCount? in
            guard Int(offset) <= period.latestForecastDay, includeBacklog || offset >= 0 else { return nil }
            return DailyCardCount(offset: Int(offset), count: Int(count))
        }
        return DueForecast(
            days: days.sorted { $0.offset < $1.offset },
            hasBacklog: future.haveBacklog,
            dailyLoad: Int(future.dailyLoad)
        )
    }
}

/// The sentence under Future Due's title. It never claims "about 0 cards a
/// day": a few cards over a long period are given as a total instead.
enum ForecastReading: Equatable {
    case noCards
    case total(cards: Int, days: Int)
    case daily(average: Int, days: Int)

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
        }
    }
}
