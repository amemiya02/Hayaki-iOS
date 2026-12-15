import AnkiProto
import Foundation

/// The deck Continue goes on to from the finished screen, with the cards it
/// has left today.
public struct NextStudyDeck: Equatable, Sendable {
    public let deck: StudyDeck
    /// New, learning and due cards left today in the deck and its children.
    public let count: Int

    public init(deck: StudyDeck, count: Int) {
        self.deck = deck
        self.count = count
    }

    /// The deck to continue with after `finishedID`: the first after it in
    /// the deck list's order, starting again from the top, that has cards
    /// left today. The finished deck and the decks inside it are skipped; a
    /// deck whose cards are all in its child decks gives way to the first of
    /// those, so Continue goes deck by deck as the list reads. Nil when no
    /// other deck has cards left.
    static func after(_ finishedID: Int64, in decks: [DeckListEntry]) -> NextStudyDeck? {
        var order: [(entry: DeckListEntry, insideFinished: Bool)] = []
        func visit(_ entries: [DeckListEntry], insideFinished: Bool) {
            for entry in entries {
                let inside = insideFinished || entry.id == finishedID
                order.append((entry, inside))
                visit(entry.children, insideFinished: inside)
            }
        }
        visit(decks, insideFinished: false)
        guard !order.isEmpty else { return nil }
        // From the deck after the finished one, or from the top.
        let start = order.firstIndex { $0.entry.id == finishedID } ?? order.count - 1
        for offset in 1...order.count {
            let (entry, inside) = order[(start + offset) % order.count]
            guard !inside, entry.count > 0, !entry.children.contains(where: { $0.count > 0 }) else { continue }
            return NextStudyDeck(deck: StudyDeck(id: entry.id, name: entry.name), count: entry.count)
        }
        return nil
    }
}

/// One deck of the deck list, in the order the Decks screen shows it, with
/// the cards it and its children have left today.
struct DeckListEntry: Equatable {
    let id: Int64
    /// The deck's own name, without its parents'.
    let name: String
    let count: Int
    let children: [DeckListEntry]

    init(id: Int64, name: String, count: Int, children: [DeckListEntry] = []) {
        self.id = id
        self.name = name
        self.count = count
        self.children = children
    }

    init(_ node: Anki_Decks_DeckTreeNode) {
        id = node.deckID
        name = node.name
        count = Int(node.newCount) + Int(node.learnCount) + Int(node.reviewCount)
        children = node.children.map(DeckListEntry.init)
    }
}

/// A daily limit the finished deck reached while it has more cards.
public struct DailyLimitReached: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case new, review
    }

    public let kind: Kind
    /// Cards studied in the deck today that count toward the limit. New
    /// cards count toward the review limit too, unless the collection has
    /// them ignore it.
    public let studied: Int
    /// The deck's limit for today.
    public let limit: Int

    /// "New card limit reached · 20 of 20".
    func text(bundle: Bundle = .module, locale: Locale = .current) -> String {
        switch kind {
        case .new:
            String(localized: "New card limit reached · \(studied) of \(limit)", bundle: bundle, locale: locale, comment: "Finished screen: the deck's daily limit of new cards is reached; how many were studied of the limit.")
        case .review:
            String(localized: "Review limit reached · \(studied) of \(limit)", bundle: bundle, locale: locale, comment: "Finished screen: the deck's daily review limit is reached; how many were studied of the limit.")
        }
    }
}

/// When studying can go on: a learning card later today, or the next day.
public enum WhenNext: Equatable, Sendable {
    /// A learning card comes due at this time today.
    case learning(at: Date)
    /// Nothing more today; the next day starts at this hour.
    case newDay(hour: Int)

    /// How long until a learning card comes due, or nil for a new day.
    func remaining(at now: Date) -> TimeInterval? {
        if case .learning(let date) = self { max(0, date.timeIntervalSince(now)) } else { nil }
    }

    /// "Next card in 8 min" or "New day starts at 4:00 AM".
    func text(
        at now: Date = .now, bundle: Bundle = .module, locale: Locale = .current,
        timeZone: TimeZone = .current
    ) -> String {
        switch self {
        case .learning(let date):
            let wait = Self.waitText(max(0, date.timeIntervalSince(now)), locale: locale)
            return String(localized: "Next card in \(wait)", bundle: bundle, locale: locale, comment: "Finished screen: how long until the next learning card comes due, such as \"8 min\".")
        case .newDay(let hour):
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let start = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now) ?? now
            var style = Date.FormatStyle(date: .omitted, time: .shortened).locale(locale)
            style.timeZone = timeZone
            let time = start.formatted(style)
            return String(localized: "New day starts at \(time)", bundle: bundle, locale: locale, comment: "Finished screen: the time the next study day begins, from the collection's preferences, such as \"4:00 AM\".")
        }
    }

    /// "8 min", rounded up, or "45 sec" in the last minute.
    static func waitText(_ seconds: TimeInterval, locale: Locale) -> String {
        let duration = Duration.seconds(seconds.rounded(.up))
        if seconds < 60 {
            return duration.formatted(.units(allowed: [.seconds], width: .abbreviated).locale(locale))
        }
        return duration.formatted(.units(
            allowed: [.hours, .minutes], width: .abbreviated, maximumUnitCount: 2,
            fractionalPart: .hide(rounded: .up)
        ).locale(locale))
    }
}

extension SessionSummary {
    /// When studying can go on: the next learning card when one is due
    /// later today, otherwise the start of the next day.
    public var whenNext: WhenNext {
        nextLearningAt.map { .learning(at: $0) } ?? .newDay(hour: rolloverHour)
    }
}

extension RatingBreakdown {
    /// The share of reviews answered Good or Easy, as a whole percentage;
    /// nil when there were none.
    public var goodOrEasyPercent: Int? {
        guard total > 0 else { return nil }
        return Int((Double(self[.good] + self[.easy]) * 100 / Double(total)).rounded())
    }

    /// Each rating given, in order, with its share of the reviews, for the
    /// stacked bar. Ratings not given are left out.
    public var shares: [(rating: Rating, share: Double)] {
        guard total > 0 else { return [] }
        return Rating.allCases.compactMap { rating in
            self[rating] > 0 ? (rating, Double(self[rating]) / Double(total)) : nil
        }
    }
}

enum FinishedText {
    /// The deck's description as plain text: the core renders it as HTML.
    static func plainText(fromHTML html: String) -> String {
        var text = html
        let breaks = #"<br\s*/?>|</(p|div|li|h[1-6]|tr)>"#
        text = text.replacingOccurrences(of: breaks, with: "\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: #"<[^>]*>"#, with: "", options: .regularExpression)
        let entities = ["&nbsp;": " ", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&amp;": "&"]
        for (entity, character) in entities {
            text = text.replacingOccurrences(of: entity, with: character, options: .caseInsensitive)
        }
        text = text.replacingOccurrences(of: #"[ \t]+\n"#, with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The session's studying time: "3 min", "1 hr, 5 min", or "45 sec".
    static func duration(_ duration: Duration, locale: Locale = .current) -> String {
        let seconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        if seconds < 60 {
            return Duration.seconds(seconds.rounded()).formatted(.units(allowed: [.seconds], width: .abbreviated).locale(locale))
        }
        return Duration.seconds(seconds).formatted(.units(
            allowed: [.hours, .minutes], width: .abbreviated, maximumUnitCount: 2,
            fractionalPart: .hide(rounded: .toNearestOrAwayFromZero)
        ).locale(locale))
    }
}
