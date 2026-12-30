import AnkiCore
import AnkiProto
import CollectionStore
import Foundation
import Observation
import StudyFeature

/// One deck in the deck list, with today's counts and its child decks.
public struct DeckNode: Identifiable, Equatable, Sendable {
    public let id: Int64
    /// The deck's own name, without its parents' names.
    public let name: String
    /// The deck's name with its parents' names, as Anki stores it, such as
    /// "Languages::Japanese".
    public let fullName: String
    public let counts: DeckCounts
    /// Whether the learner collapsed this deck, hiding its child decks.
    public internal(set) var isCollapsed: Bool
    /// Whether this is a filtered deck, which borrows cards from other decks.
    public let isFiltered: Bool
    public internal(set) var children: [DeckNode]
    /// All cards in the deck and its child decks, whatever their state.
    public let totalCards: Int

    init(_ node: Anki_Decks_DeckTreeNode, parentName: String? = nil) {
        id = node.deckID
        name = node.name
        fullName = parentName.map { "\($0)::\(node.name)" } ?? node.name
        counts = DeckCounts(
            new: Int(node.newCount),
            learning: Int(node.learnCount),
            due: Int(node.reviewCount)
        )
        isCollapsed = node.collapsed
        isFiltered = node.filtered
        children = node.children.map { [fullName] child in DeckNode(child, parentName: fullName) }
        totalCards = Int(node.totalIncludingChildren)
    }
}

/// One row of the deck list: a deck whose parents are all expanded, and how
/// deep it sits (0 for a top-level deck).
public struct DeckRowItem: Identifiable, Equatable, Sendable {
    public let deck: DeckNode
    public let depth: Int

    public var id: DeckNode.ID { deck.id }
}

/// How many cards of a deck, including its child decks, can be studied today,
/// as the core reports them after applying the deck's daily limits.
public struct DeckCounts: Equatable, Sendable {
    public let new: Int
    public let learning: Int
    public let due: Int

    public init(new: Int, learning: Int, due: Int) {
        self.new = new
        self.learning = learning
        self.due = due
    }

    public var total: Int { new + learning + due }
    public var isEmpty: Bool { total == 0 }
}

/// The deck list: every deck as a nested list with today's counts.
@MainActor
@Observable
public final class DeckListModel {
    public enum State: Equatable {
        case loading
        case loaded
        case failed(message: String)
    }

    public private(set) var state: State = .loading
    public internal(set) var decks: [DeckNode] = []
    /// Answers recorded since the current study day began.
    public private(set) var studiedToday = 0
    /// The deck the list marks as current. The core's current deck at first;
    /// from then on the deck last opened here, so that an import or a sync
    /// with another current deck does not move the mark. Once a session
    /// closes it is the core's again: Continue may have gone on to others.
    public private(set) var currentDeckID: DeckNode.ID?
    /// How fast this collection is usually studied, for the minutes left;
    /// nil when the core could not say.
    private(set) var estimate: StudyEstimate?
    /// When cards come back, read once nothing is left today.
    private(set) var nextCards: TodaySummary.Next?

    /// New, learning and due cards left today over all decks. Summing the
    /// top-level decks avoids double-counting subdecks or using the capped
    /// aggregate from the core's root node.
    public var dueToday: Int { today.total }

    /// Today's new, learning and due cards over all decks, for the Today
    /// strip. Summing the top-level decks avoids double-counting subdecks.
    public var today: DeckCounts {
        DeckCounts(
            new: decks.reduce(0) { $0 + $1.counts.new },
            learning: decks.reduce(0) { $0 + $1.counts.learning },
            due: decks.reduce(0) { $0 + $1.counts.due }
        )
    }

    /// Today over the whole collection, for the Today strip and the Study
    /// action: the cards left, the answers so far, about how many minutes
    /// are left, and when cards come back once nothing is.
    public var summary: TodaySummary {
        let counts = today
        return TodaySummary(
            counts: counts,
            studied: studiedToday,
            // A few cards still take about a minute, never "about 0 min".
            minutes: counts.isEmpty ? nil : estimate?.remainingMinutes(
                for: StudyCounts(new: counts.new, learning: counts.learning, due: counts.due)
            ),
            next: counts.isEmpty ? nextCards : nil
        )
    }

    /// The decks as the list shows them, one row each: every top-level deck,
    /// and below each expanded deck its child decks, indented one level.
    public var rows: [DeckRowItem] {
        func rows(_ decks: [DeckNode], depth: Int) -> [DeckRowItem] {
            decks.flatMap { deck in
                [DeckRowItem(deck: deck, depth: depth)]
                    + (deck.isCollapsed ? [] : rows(deck.children, depth: depth + 1))
            }
        }
        return rows(decks, depth: 0)
    }

    /// The current deck: the one last studied or opened.
    public var currentDeck: DeckNode? {
        currentDeckID.flatMap(deck)
    }

    /// Marks the deck the learner opens as the current one, at once.
    func select(_ id: DeckNode.ID) {
        currentDeckID = id
        followsCoreDeck = false
    }

    /// A study session closed: the next refresh marks the core's current
    /// deck, the one studied last, which Continue may have changed.
    func sessionDidClose() {
        followsCoreDeck = true
    }

    /// The deck the Study action opens: the current deck while it has cards
    /// left today, otherwise the first deck in the list that does. From there
    /// Continue on the finished screen goes through the others. Nil when
    /// nothing is left.
    var deckToStudy: DeckNode? {
        func first(_ decks: [DeckNode]) -> DeckNode? {
            for deck in decks {
                if !deck.counts.isEmpty { return deck }
                if let below = first(deck.children) { return below }
            }
            return nil
        }
        if let currentDeck, !currentDeck.counts.isEmpty { return currentDeck }
        return first(decks)
    }

    /// Whether the collection has no decks to show, as on first launch, so
    /// the screen welcomes the learner instead. Anki always keeps a Default
    /// deck: empty and alone, it does not count. A deck the learner just
    /// created does, though it has no cards yet.
    public var hasNoDecks: Bool {
        state == .loaded && decks.allSatisfy { deck in
            deck.id == Self.defaultDeckID && deck.children.isEmpty && deck.totalCards == 0
        }
    }

    @ObservationIgnored let store: CollectionStore
    @ObservationIgnored private var refreshedRevision: UInt64?
    @ObservationIgnored private var followsCoreDeck = false
    /// How many calls of `run()` keep the list current.
    @ObservationIgnored private var runs = 0
    /// The one refresh waiting for the time the list next changes by itself.
    @ObservationIgnored private var timedRefresh: Task<Void, Never>?

    /// Changes after which the decks or their counts may differ.
    private static let relevantChanges: CollectionChange = [.deck, .deckCollapse, .card, .config, .deckConfig, .studyQueues]

    public init(store: CollectionStore) {
        self.store = store
    }

    /// What a refresh reads from the core.
    private struct Reading: Sendable {
        let decks: [DeckNode]
        let currentDeckID: DeckNode.ID
        let nextDayAt: Date
        let studiedToday: Int
        // Extras: without them the strip shows the count alone.
        let estimate: StudyEstimate?
        let learningAt: Date?
    }

    /// Reads the deck list and today's counts from the core.
    public func refresh() async {
        let revision = store.changeRevision
        let now = Date.now
        do {
            // In one job, or each read could wait behind the counts that the
            // reminders and widgets read for the days ahead.
            let reading = try await store.readingDueDeckTree { core, root throws(CoreError) in
                let coreDeck = try core.perform(.getCurrentDeck())
                let nextDayAt = try core.perform(.schedTimingToday()).nextDayAt
                let learnAhead = (try? core.perform(.getPreferences()).scheduling.learnAheadSecs) ?? 0
                return Reading(
                    decks: root.children.map { DeckNode($0) },
                    currentDeckID: coreDeck.id,
                    nextDayAt: Date(timeIntervalSince1970: TimeInterval(nextDayAt)),
                    studiedToday: try core.answersToday(nextDayAt: nextDayAt),
                    estimate: try? StudyEstimate.read(from: core, nextDayAt: nextDayAt),
                    learningAt: try? core.nextLearningCard(after: now, learnAhead: TimeInterval(learnAhead))
                )
            }
            let nextCards = reading.decks.allSatisfy(\.counts.isEmpty)
                ? TodaySummary.Next(learningAt: reading.learningAt, nextDayAt: reading.nextDayAt)
                : nil
            // Refreshes can overlap; keep what a newer one has shown.
            if let refreshedRevision, revision < refreshedRevision { return }
            decks = reading.decks
            studiedToday = reading.studiedToday
            if followsCoreDeck || currentDeckID.flatMap(deck) == nil {
                currentDeckID = reading.currentDeckID
                followsCoreDeck = false
            }
            estimate = reading.estimate
            self.nextCards = nextCards
            refreshedRevision = revision
            state = .loaded
            refresh(at: Self.nextRefresh(
                nextDayAt: reading.nextDayAt, learningAt: reading.learningAt, next: nextCards, now: now
            ))
        } catch {
            guard !Task.isCancelled else { return }
            state = .failed(message: error.localizedDescription)
        }
    }

    /// When the list next changes with no change to the collection: a
    /// learning card comes back (or its countdown drops by a minute), the next
    /// study day starts, or midnight turns the strip's "tomorrow" into "today".
    static func nextRefresh(
        nextDayAt: Date, learningAt: Date?, next: TodaySummary.Next?, now: Date = .now, calendar: Calendar = .current
    ) -> Date {
        var date = min(nextDayAt, learningAt ?? nextDayAt)
        switch next {
        case .learning(let seconds) where seconds > 60:
            // Count down minute by minute while "Next card in N min" is shown.
            let untilNextMinute = TimeInterval((seconds - 1) % 60 + 1)
            date = min(date, now.addingTimeInterval(untilNextMinute))
        case .tomorrow(let start):
            date = min(date, calendar.startOfDay(for: start))
        case .learning, .today, nil:
            break
        }
        return date
    }

    /// Refreshes once more at `date`, in place of any refresh still waiting,
    /// while `run()` keeps the list current.
    private func refresh(at date: Date) {
        timedRefresh?.cancel()
        timedRefresh = nil
        guard runs > 0 else { return }
        timedRefresh = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(date.timeIntervalSinceNow, 1)))
            // The collection may be closed for a moment while a Profile opens
            // or a package is exported.
            guard !Task.isCancelled, let self, store.allowsNewProfileWork else { return }
            await refresh()
        }
    }

    /// Shows the deck list, then keeps it current whenever the collection
    /// changes in a way that could alter it, and when time alone does, until
    /// the calling task is cancelled. The deck list's owner runs this in its
    /// `.task`, which ends with the collection and the Profile it shows.
    public func run() async {
        runs += 1
        defer {
            runs -= 1
            if runs == 0 {
                timedRefresh?.cancel()
                timedRefresh = nil
            }
        }
        // Subscribed before reading, so no change in between is missed. A new
        // subscription each time: SwiftUI cancels and restarts the task when
        // the screen disappears and reappears, and cancelling ends a stream.
        let changes = store.changes()
        await refresh()
        for await change in changes where !change.isDisjoint(with: Self.relevantChanges) {
            // Skip duplicate refresh when a management action just refreshed this exact revision.
            if refreshedRevision == store.changeRevision, state == .loaded { continue }
            await refresh()
        }
    }
}
