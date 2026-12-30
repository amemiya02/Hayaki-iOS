import Foundation
import HayakiAppearance
import Synchronization

/// Where a card stands in Anki's queues, as the collection stores it.
public struct CardSchedule: Equatable, Sendable {
    /// Anki's queue: -3 and -2 buried, -1 suspended, 0 new, 1 learning
    /// (due is a time), 2 review, 3 learning across days, 4 preview.
    public var queue: Int
    /// Anki's card type: 0 new, 1 learning, 2 review, 3 relearning.
    public var type: Int
    /// For queues 1 and 4 a Unix time in seconds; for 2 and 3 a day number,
    /// counted like `daysElapsed`; for new cards a position.
    public var due: Int64
    /// The due date kept while the card is in a filtered deck, else 0.
    public var originalDue: Int64
    /// The deck the card returns to from a filtered deck, else 0.
    public var originalDeckID: Int64

    public init(queue: Int, type: Int, due: Int64, originalDue: Int64 = 0, originalDeckID: Int64 = 0) {
        self.queue = queue
        self.type = type
        self.due = due
        self.originalDue = originalDue
        self.originalDeckID = originalDeckID
    }

    /// The due date Anki shows for a card in a filtered deck: the one it
    /// keeps from its home deck.
    var originalOrCurrentDue: Int64 {
        originalDeckID != 0 && originalDue != 0 ? originalDue : due
    }
}

/// The trailing label of a Browse row: when the card is due, relative to
/// today ("in 3d", "Today"), or its state ("New", "Suspended"), colored by
/// its queue.
public struct DueLabel: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case new, learning, review, suspended, buried
    }

    public enum Timing: Equatable, Sendable {
        /// New, suspended and buried cards have no due date to show.
        case none
        /// Due today, or a learning card whose time has come.
        case today
        /// Due in this many days, at least one.
        case inDays(Int)
        /// Was due this many days ago, at least one; still due.
        case daysAgo(Int)
        /// A learning card due later today, in this many seconds.
        case inSeconds(Int)
    }

    /// How the label is colored.
    public enum Tone: Equatable, Sendable {
        /// The queue's signal: New, Learning or Due.
        case signal(SemanticColor)
        /// A review not due yet.
        case secondary
        /// Suspended or buried: the lowest text tone.
        case tertiary
    }

    public let kind: Kind
    public let timing: Timing

    public init(kind: Kind, timing: Timing) {
        self.kind = kind
        self.timing = timing
    }

    /// The label of a card, given the collection's day (`daysElapsed` from
    /// the scheduler's timing) and the current time in Unix seconds.
    public init(_ card: CardSchedule, daysElapsed: Int, now: Int64) {
        let due = card.originalOrCurrentDue
        func days(_ kind: Kind) -> DueLabel {
            let difference = Int(clamping: due - Int64(daysElapsed))
            let timing: Timing = difference == 0 ? .today : difference > 0 ? .inDays(difference) : .daysAgo(-difference)
            return DueLabel(kind: kind, timing: timing)
        }
        func time(_ kind: Kind) -> DueLabel {
            let seconds = Int(clamping: due - now)
            return DueLabel(kind: kind, timing: seconds > 0 ? .inSeconds(seconds) : .today)
        }
        // Queues that mix the two: times are above any day number.
        func timeOrDays(_ kind: Kind) -> DueLabel { due > 1_000_000_000 ? time(kind) : days(kind) }
        switch card.queue {
        case -1: self = DueLabel(kind: .suspended, timing: .none)
        case -3, -2: self = DueLabel(kind: .buried, timing: .none)
        case _ where card.queue == 0 || card.type == 0: self = DueLabel(kind: .new, timing: .none)
        case 1: self = time(.learning)
        // Preview cards of a filtered deck are timed in seconds, like learning.
        case 4: self = timeOrDays(.learning)
        case 3: self = days(.learning)
        // A filtered deck that doesn't reschedule puts learning cards in the
        // review queue too.
        default: self = card.type == 1 || card.type == 3 ? timeOrDays(.learning) : days(.review)
        }
    }

    /// The label of a note: its card due soonest, else New if it has a new
    /// card, else Buried or Suspended.
    public init?(note cards: [CardSchedule], daysElapsed: Int, now: Int64) {
        let labels = cards.map { DueLabel($0, daysElapsed: daysElapsed, now: now) }
        if let soonest = labels.compactMap({ label in label.order.map { (label, $0) } }).min(by: { $0.1 < $1.1 }) {
            self = soonest.0
        } else if let label = labels.first(where: { $0.kind == .new })
                    ?? labels.first(where: { $0.kind == .buried })
                    ?? labels.first {
            self = label
        } else {
            return nil
        }
    }

    /// When the label's card is due, in days from now, for comparing cards of
    /// a note; nil without a due date.
    private var order: Double? {
        switch timing {
        case .none: nil
        case .today: 0
        case .inDays(let days): Double(days)
        case .daysAgo(let days): -Double(days)
        case .inSeconds(let seconds): Double(seconds) / 86_400
        }
    }

    public var tone: Tone {
        switch kind {
        case .new: .signal(.new)
        case .learning: .signal(.learning)
        case .review:
            switch timing {
            case .today, .daysAgo: .signal(.due)
            case .none, .inDays, .inSeconds: .secondary
            }
        case .suspended, .buried: .tertiary
        }
    }

    /// The label as shown: "in 3d", "Today", "New", "Suspended".
    public func text(locale: Locale = .current) -> String {
        format(locale: locale, style: .abbreviated)
    }

    /// The label as VoiceOver speaks it, with whole words: "in 3 days".
    public func spokenText(locale: Locale = .current) -> String {
        format(locale: locale, style: .full)
    }

    private func format(locale: Locale, style: RelativeDateTimeFormatter.UnitsStyle) -> String {
        switch (kind, timing) {
        case (.new, _): return String(localized: "New", bundle: .module)
        case (.suspended, _): return String(localized: "Suspended", bundle: .module)
        case (.buried, _): return String(localized: "Buried", bundle: .module)
        case (_, .none), (_, .today): return String(localized: "Today", bundle: .module, comment: "Browse row: a card due today.")
        case (_, .inDays(let days)): return Self.relative(Double(days) * 86_400, locale: locale, style: style)
        case (_, .daysAgo(let days)): return Self.relative(-Double(days) * 86_400, locale: locale, style: style)
        case (_, .inSeconds(let seconds)): return Self.relative(Double(max(seconds, 60)), locale: locale, style: style)
        }
    }

    private struct FormatterKey: Hashable {
        let locale: Locale
        let style: RelativeDateTimeFormatter.UnitsStyle
    }

    /// The formatters made so far: a row needs two each time it is drawn.
    private static let formatters = Mutex<[FormatterKey: RelativeDateTimeFormatter]>([:])

    private static func relative(_ interval: TimeInterval, locale: Locale, style: RelativeDateTimeFormatter.UnitsStyle) -> String {
        formatters.withLock { formatters in
            let key = FormatterKey(locale: locale, style: style)
            if let formatter = formatters[key] { return formatter.localizedString(fromTimeInterval: interval) }
            let formatter = RelativeDateTimeFormatter()
            formatter.locale = locale
            formatter.unitsStyle = style
            formatter.dateTimeStyle = .numeric
            formatters[key] = formatter
            return formatter.localizedString(fromTimeInterval: interval)
        }
    }
}
