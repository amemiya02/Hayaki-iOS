import AnkiCore
import AnkiProto
import CollectionStore
import Foundation

/// How long the cards left today will take, estimated as Android's
/// `Scheduler.eta` does: from the review log of the last ten days, the
/// average answer time and success rate of new cards, review cards and
/// relearning cards, plus the relearning steps the expected failures add.
/// Without history a review takes 20 seconds and always succeeds.
///
/// The study bar shows it for one deck, and Decks for the whole collection.
public struct StudyEstimate: Equatable, Sendable {
    /// Success rates (0...1) and average answer times (milliseconds) by the
    /// review log's kind of review.
    var newRate: Double
    var newTime: Double
    var reviewRate: Double
    var reviewTime: Double
    var relearnRate: Double
    var relearnTime: Double

    /// The estimate with no history: 20 seconds a review, every one a success.
    public init(
        newRate: Double = 0, newTime: Double = 0,
        reviewRate: Double = 0, reviewTime: Double = 0,
        relearnRate: Double = 0, relearnTime: Double = 0
    ) {
        // As on Android, a missing average (no reviews of that kind) falls
        // back to 20 seconds and a 100% success rate.
        self.newRate = newRate == 0 ? 1 : newRate
        self.newTime = newTime == 0 ? 20_000 : newTime
        self.reviewRate = reviewRate == 0 ? 1 : reviewRate
        self.reviewTime = reviewTime == 0 ? 20_000 : reviewTime
        self.relearnRate = relearnRate == 0 ? 1 : relearnRate
        self.relearnTime = relearnTime == 0 ? 20_000 : relearnTime
    }

    /// Minutes to finish `counts`, rounded, as Android's `Scheduler.eta`: a
    /// card or two may round to none.
    func minutes(for counts: StudyCounts) -> Int {
        let newTotal = newTime * Double(counts.new)
        let learningTotal = relearnTime * Double(counts.learning)
        let reviewTotal = reviewTime * Double(counts.due)

        // Every failure becomes a relearning step; each new card is assumed
        // to make one. Failures of those steps make more, until none are left.
        var toRelearn = counts.new
        toRelearn += Int((Double(counts.learning) * (1 - relearnRate)).rounded(.up))
        toRelearn += Int((Double(counts.due) * (1 - reviewRate)).rounded(.up))
        let stepRate = max(relearnRate, 0.05)
        var futureSteps = 0
        repeat {
            let failures = Int((1 - stepRate) * Double(toRelearn))
            futureSteps += failures
            toRelearn = failures
        } while toRelearn > 1
        let total = newTotal + learningTotal + reviewTotal + relearnTime * Double(futureSteps)
        return Int((total / 60_000).rounded())
    }

    /// The minutes shown for the cards left: at least one while any is left.
    public func remainingMinutes(for counts: StudyCounts) -> Int {
        let left = counts.new + counts.learning + counts.due
        return left == 0 ? 0 : max(1, minutes(for: counts))
    }

    /// Reads the averages from the collection's review log, or falls back to
    /// the estimate with no history.
    static func load(from store: CollectionStore) async -> StudyEstimate {
        let estimate = try? await store.core.inOneJob { core throws(CoreError) in
            try read(from: core, nextDayAt: core.perform(.schedTimingToday()).nextDayAt)
        }
        return estimate ?? StudyEstimate()
    }

    /// Reads the averages of the ten days before the current study day ends.
    /// The review log does not record decks, so they cover the whole
    /// collection.
    public static func read(from core: CoreJob, nextDayAt: Int64) throws(CoreError) -> StudyEstimate {
        // The review log's kinds: 0 learning (a new card), 1 review, 2
        // relearning, 3 an early review in a filtered deck.
        let sql = """
            select \
            avg(case when type = 0 then case when ease > 1 then 1.0 else 0.0 end else null end), \
            avg(case when type = 0 then time else null end), \
            avg(case when type in (1, 3) then case when ease > 1 then 1.0 else 0.0 end else null end), \
            avg(case when type in (1, 3) then time else null end), \
            avg(case when type = 2 then case when ease > 1 then 1.0 else 0.0 end else null end), \
            avg(case when type = 2 then time else null end) \
            from revlog where id > ?
            """
        let since = (nextDayAt - 10 * 86_400) * 1000
        let request: [String: Any] = ["kind": "query", "sql": sql, "args": [since], "first_row_only": true]
        let json = (try? JSONSerialization.data(withJSONObject: request)) ?? Data()
        let row = try core.perform(.runDbCommandProto(.with { $0.json = json })).result.rows.first?.fields ?? []
        func value(_ index: Int) -> Double {
            guard row.indices.contains(index) else { return 0 }
            switch row[index].data {
            case .doubleValue(let value): return value
            case .longValue(let value): return Double(value)
            default: return 0
            }
        }
        return StudyEstimate(
            newRate: value(0), newTime: value(1),
            reviewRate: value(2), reviewTime: value(3),
            relearnRate: value(4), relearnTime: value(5)
        )
    }
}

/// The study bar's second line: the new, learning and due cards left, each
/// number with its word, "8 new · 1 learning · 12 due", the current card's
/// queue marked.
struct StudyBarCounts: Equatable {
    typealias Queue = StudySessionModel.ActiveQueue

    let counts: StudyCounts
    /// The queue the card on screen came from.
    let current: Queue?
    /// About how many minutes the cards left will take; nil until the
    /// averages are read.
    let minutes: Int?

    struct Segment: Equatable, Identifiable {
        let queue: Queue
        let value: Int
        let isCurrent: Bool

        var id: Queue { queue }
    }

    var segments: [Segment] {
        [(Queue.new, counts.new), (.learning, counts.learning), (.due, counts.due)].map { queue, value in
            Segment(queue: queue, value: value, isCurrent: queue == current)
        }
    }

    /// The word after a count, in the study bar's lower case: "new",
    /// "learning", "due".
    static func word(for queue: Queue, bundle: Bundle = .module, locale: Locale = .current) -> String {
        switch queue {
        case .new:
            String(localized: "new", bundle: bundle, locale: locale, comment: "Study bar: after the number of new cards left, as in \"8 new\". Lower case in English.")
        case .learning:
            String(localized: "learning", bundle: bundle, locale: locale, comment: "Study bar: after the number of learning cards left, as in \"1 learning\". Lower case in English.")
        case .due:
            String(localized: "due", bundle: bundle, locale: locale, comment: "Study bar: after the number of cards due for review, as in \"12 due\". Lower case in English.")
        }
    }

    /// The line as it reads with its words: "8 new · 1 learning · 12 due".
    func text(bundle: Bundle = .module, locale: Locale = .current) -> String {
        segments.map { segment in
            "\(segment.value.formatted(.number.locale(locale))) \(Self.word(for: segment.queue, bundle: bundle, locale: locale))"
        }
        .joined(separator: " · ")
    }

    /// What VoiceOver reads, whether or not the words fit on screen:
    /// "8 new, 1 learning, 12 due, current: due, about 9 minutes." The time
    /// is left out while it is not known, as on screen.
    func accessibilityLabel(bundle: Bundle = .module, locale: Locale = .current) -> String {
        let (new, learning, due) = (counts.new, counts.learning, counts.due)
        let queue = current.map { Self.word(for: $0, bundle: bundle, locale: locale) }
        let time = minutes.map { Self.spokenMinutes($0, bundle: bundle, locale: locale) }
        return switch (queue, time) {
        case (let queue?, let time?):
            String(
                localized: "\(new) new, \(learning) learning, \(due) due, current: \(queue), about \(time).",
                bundle: bundle, locale: locale,
                comment: "VoiceOver label of the study bar's counts: the cards left in each queue, the queue of the card on screen (one of the words new, learning, due) and about how long they take, such as \"9 minutes\" or \"2 hours, 37 minutes\"."
            )
        case (let queue?, nil):
            String(
                localized: "\(new) new, \(learning) learning, \(due) due, current: \(queue).",
                bundle: bundle, locale: locale,
                comment: "VoiceOver label of the study bar's counts until the time left is known: the cards left in each queue and the queue of the card on screen (one of the words new, learning, due)."
            )
        case (nil, let time?):
            String(
                localized: "\(new) new, \(learning) learning, \(due) due, about \(time).",
                bundle: bundle, locale: locale,
                comment: "VoiceOver label of the study bar's counts when no card is shown: the cards left in each queue and about how long they take, such as \"9 minutes\"."
            )
        case (nil, nil):
            String(
                localized: "\(new) new, \(learning) learning, \(due) due.",
                bundle: bundle, locale: locale,
                comment: "VoiceOver label of the study bar's counts when no card is shown and the time left is not known."
            )
        }
    }

    /// The remaining time after the deck's name: "9 min", and from an hour on
    /// "2 hr 37 min", as Decks writes it.
    static func minutesText(_ minutes: Int, bundle: Bundle = .module, locale: Locale = .current) -> String {
        guard minutes < 60 else { return duration(minutes, width: .condensedAbbreviated, locale: locale) }
        return String(localized: "\(minutes) min", bundle: bundle, locale: locale, comment: "Study bar: the minutes the cards left will take when they are under an hour, after the deck's name, as in \"N3 · 9 min\".")
    }

    /// The same time in words: "9 minutes", "2 hours, 37 minutes".
    private static func spokenMinutes(_ minutes: Int, bundle: Bundle, locale: Locale) -> String {
        guard minutes < 60 else { return duration(minutes, width: .wide, locale: locale) }
        return String(localized: "\(minutes) minutes", bundle: bundle, locale: locale, comment: "VoiceOver label of the study bar's counts: how long the cards left take when that is under an hour, as in \"about 9 minutes\".")
    }

    private static func duration(_ minutes: Int, width: Duration.UnitsFormatStyle.UnitWidth, locale: Locale) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: width).locale(locale))
    }
}
