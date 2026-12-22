import AnkiCore
import AnkiProto
import Foundation

/// Today over the whole collection: what the Today strip and the Study
/// action show.
public struct TodaySummary: Equatable, Sendable {
    /// When cards come back once nothing is left today.
    public enum Next: Equatable, Sendable {
        /// A learning card comes back later today, after this many seconds.
        case learning(inSeconds: Int)
        /// Nothing comes back before the next study day, which starts at this
        /// time later today: it is after midnight, before the rollover hour.
        case today(at: Date)
        /// Nothing comes back before the next study day, which starts at this
        /// time tomorrow.
        case tomorrow(at: Date)
    }

    /// New, learning and due cards left today over all decks.
    public var counts: DeckCounts
    /// Answers recorded since the current study day began.
    public var studied: Int
    /// About how long the cards left take, in minutes, or nil without an
    /// estimate.
    public var minutes: Int?
    /// When cards come back, once nothing is left; nil while cards remain.
    public var next: Next?

    public init(counts: DeckCounts, studied: Int, minutes: Int? = nil, next: Next? = nil) {
        self.counts = counts
        self.studied = studied
        self.minutes = minutes
        self.next = next
    }

    /// Cards left today over all decks.
    public var remaining: Int { counts.total }

    /// Whether every card for today has been studied.
    public var isCaughtUp: Bool { remaining == 0 }

    /// Nothing was studied today and nothing is left: the strip hides and the
    /// list starts at the top.
    public var isHidden: Bool { remaining == 0 && studied == 0 }
}

extension TodaySummary.Next {
    /// When the next card comes back once nothing is left today: the next
    /// learning card when it is due before the day ends, shown as Anki's
    /// congratulations screen counts it (at least a minute), or else the
    /// start of the next day.
    init(learningAt: Date?, nextDayAt: Date, now: Date = .now) {
        if let learningAt, learningAt < nextDayAt {
            self = .learning(inSeconds: Int(max(learningAt.timeIntervalSince(now), 60)))
        } else {
            self = .nextDay(at: nextDayAt, now: now)
        }
    }

    /// The next study day starting at `date`. Between midnight and the
    /// rollover hour that is still today.
    static func nextDay(at date: Date, now: Date = .now, calendar: Calendar = .current) -> Self {
        calendar.isDate(date, inSameDayAs: now) ? .today(at: date) : .tomorrow(at: date)
    }
}

extension CoreClient {
    /// Answers recorded since the current study day began, as the core counts
    /// Today for its statistics: every review but manual rescheduling. Its
    /// `graphs` call gives the same number, but reads every card for it.
    func answersToday(nextDayAt: Int64) async throws(CoreError) -> Int {
        // The review log's kinds: 4 manual, 5 rescheduled.
        let row = try await firstRow(
            "select count() from revlog where id >= ? and type not in (4, 5)",
            arguments: [(nextDayAt - 86_400) * 1000]
        )
        return Int((row.first ?? nil) ?? 0)
    }

    /// When the next learning card not counted at `now` joins today's counts:
    /// once it is due within the learn-ahead limit. Nil when there is none.
    func nextLearningCard(after now: Date, learnAhead: TimeInterval) async throws(CoreError) -> Date? {
        // The core counts learning cards due before this.
        let counted = Int64(now.timeIntervalSince1970 + learnAhead)
        let row = try await firstRow("select min(due) from cards where queue = 1 and due >= ?", arguments: [counted])
        guard let due = row.first ?? nil else { return nil }
        // Due before the limit, not at it: the second after.
        return Date(timeIntervalSince1970: due - learnAhead + 1)
    }

    /// The first row of a read-only query, through the core's database proxy
    /// (as Android's `col.db` reads it); NULL comes back as nil.
    private func firstRow(_ sql: String, arguments: [Int64]) async throws(CoreError) -> [Double?] {
        let request: [String: Any] = ["kind": "query", "sql": sql, "args": arguments, "first_row_only": true]
        let json = (try? JSONSerialization.data(withJSONObject: request)) ?? Data()
        let response = try await runDbCommandProto(.with { $0.json = json })
        guard let fields = response.result.rows.first?.fields else { return [] }
        return fields.map { field in
            switch field.data {
            case .doubleValue(let value): value
            case .longValue(let value): Double(value)
            case .stringValue(let value): Double(value)
            case .blobValue, nil: nil
            }
        }
    }
}
