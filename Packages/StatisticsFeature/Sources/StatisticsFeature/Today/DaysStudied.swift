import Foundation

/// On how many of the last 30 study days, today included, the learner
/// reviewed cards.
public struct DaysStudied: Equatable, Sendable {
    /// The days looked at, whatever period the charts show.
    public static let window = 30

    public let days: Int

    /// "18 of 30"
    func text(bundle: Bundle = .module, locale: Locale = .current) -> String {
        String(
            localized: "\(days) of \(Self.window)", bundle: bundle, locale: locale,
            comment: "Today in Statistics, above \"Days studied\": the days with reviews, out of the last 30 days, as in \"18 of 30\"."
        )
    }
}

extension StatisticsGraphs {
    public var daysStudied: DaysStudied {
        let counts = response.reviews.count
        let days = (1 - DaysStudied.window...0).count { day in
            guard let reviews = counts[Int32(day)] else { return false }
            return reviews.learn + reviews.relearn + reviews.young + reviews.mature + reviews.filtered > 0
        }
        return DaysStudied(days: days)
    }
}
