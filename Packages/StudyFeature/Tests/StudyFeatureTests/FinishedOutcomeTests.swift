import AnkiCore
import AnkiProto
@testable import CollectionStore
import CollectionTesting
import Foundation
@testable import StudyFeature
import Testing

/// What the finished screen offers next and says about the session.
@Suite("Finished screen")
struct FinishedOutcomeTests {
    private func bundle(_ language: String) throws -> Bundle {
        let url = try #require(Bundle.module.url(forResource: language, withExtension: "lproj"))
        return try #require(Bundle(url: url))
    }

    // MARK: Continue

    /// Languages (Japanese, Chinese), Geography, Vocabulary, as the deck list
    /// reads.
    private let decks = [
        DeckListEntry(id: 1, name: "Languages", count: 7, children: [
            DeckListEntry(id: 2, name: "Japanese", count: 3),
            DeckListEntry(id: 3, name: "Chinese", count: 4),
        ]),
        DeckListEntry(id: 4, name: "Geography", count: 0),
        DeckListEntry(id: 5, name: "Vocabulary", count: 2),
    ]

    @Test("Continue goes to the next deck in list order with cards left")
    func continueInListOrder() {
        #expect(NextStudyDeck.after(2, in: decks) == NextStudyDeck(deck: StudyDeck(id: 3, name: "Chinese"), count: 4))
        // Geography has nothing left today, so Vocabulary comes next.
        #expect(NextStudyDeck.after(3, in: decks)?.deck.id == 5)
        #expect(NextStudyDeck.after(4, in: decks)?.deck.id == 5)
    }

    @Test("After the last deck Continue starts again from the top, and a parent gives way to its children")
    func continueWrapsAround() {
        // Languages' cards are all in its children: Japanese comes first.
        #expect(NextStudyDeck.after(5, in: decks) == NextStudyDeck(deck: StudyDeck(id: 2, name: "Japanese"), count: 3))
    }

    @Test("A finished parent skips its own children")
    func continueSkipsChildren() {
        #expect(NextStudyDeck.after(1, in: decks)?.deck.id == 5)
    }

    @Test("A parent with cards of its own is offered once its children are done")
    func parentWithOwnCards() {
        let decks = [
            DeckListEntry(id: 1, name: "Languages", count: 2, children: [
                DeckListEntry(id: 2, name: "Japanese", count: 0),
            ]),
            DeckListEntry(id: 3, name: "Geography", count: 0),
        ]
        #expect(NextStudyDeck.after(3, in: decks)?.deck.id == 1)
    }

    @Test("Continue offers nothing when no other deck has cards left")
    func continueWithNothingLeft() {
        let done = [
            DeckListEntry(id: 1, name: "Languages", count: 0, children: [
                DeckListEntry(id: 2, name: "Japanese", count: 0),
            ]),
            DeckListEntry(id: 4, name: "Geography", count: 0),
        ]
        #expect(NextStudyDeck.after(4, in: done) == nil)
        #expect(NextStudyDeck.after(4, in: []) == nil)
        // The finished deck itself is never offered, even with cards counted.
        #expect(NextStudyDeck.after(5, in: [DeckListEntry(id: 5, name: "Vocabulary", count: 2)]) == nil)
    }

    @MainActor
    @Test("A finished session offers the next deck of the collection's deck list")
    func continueFromCollection() async throws {
        try await withTemporaryCollection { store in
            let first = try await store.addDeck(named: "A first")
            try await store.addBasicNotes(count: 1, toDeck: first)
            try await store.addDeck(named: "B empty")
            let child = try await store.addDeck(named: "C parent::D child")
            try await store.addBasicNotes(count: 2, toDeck: child)

            let session = StudySessionModel(store: store, deckID: first)
            await session.start()
            session.showAnswer()
            await session.answer(.easy)

            #expect(session.state.finished != nil)
            try await eventually("Continue offered") { session.nextDeck != nil }
            #expect(session.nextDeck == NextStudyDeck(deck: StudyDeck(id: child, name: "D child"), count: 2))

            let last = StudySessionModel(store: store, deckID: child)
            await last.start()
            while last.state.question != nil {
                last.showAnswer()
                await last.answer(.easy)
            }
            #expect(last.state.finished != nil)
            await last.nextDeckLookup?.value
            #expect(last.nextDeck == nil)
        }
    }

    @MainActor
    @Test("While the deck list's counts wait for RWKV, the finished screen shows at once and Continue follows", .timeLimit(.minutes(1)))
    func finishedDoesNotWaitForTheDeckTree() async throws {
        try await withTemporaryCollection { store in
            let first = try await store.addDeck(named: "First")
            let second = try await store.addDeck(named: "Second")
            try await store.addBasicNotes(count: 2, toDeck: second)
            // RWKV scheduling is on and its model is still being prepared.
            try await store.modify(.setConfigJson(.with {
                $0.key = RwkvScheduling.configKey
                $0.valueJson = Data("true".utf8)
            }))
            let (prepared, finishPreparing) = AsyncStream<Void>.makeStream()
            defer { finishPreparing.finish() }
            store.preparingRwkv = (try await store.rwkvStatus().model, Task {
                for await _ in prepared {}
                // Off again: the counts can be read without a model.
                return .with { $0.enabled = false }
            })

            let session = StudySessionModel(store: store, deckID: first)
            let started = Task { await session.start() }
            try await eventually("the finished screen shown") { session.state.finished != nil }
            #expect(session.nextDeck == nil)

            finishPreparing.finish()
            try await eventually("Continue offered") { session.nextDeck != nil }
            #expect(session.nextDeck == NextStudyDeck(deck: StudyDeck(id: second, name: "Second"), count: 2))
            await started.value
        }
    }

    @MainActor
    @Test("When the other decks cannot be read, the finished screen says why")
    func nextDeckLookupFails() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Only")
            store.rwkvPreparation.status = { _ async throws(CoreError) in
                throw CoreError(kind: .dbError, message: "The database is locked.")
            }

            let session = StudySessionModel(store: store, deckID: deck)
            await session.start()
            await session.nextDeckLookup?.value

            #expect(session.state.finished != nil)
            #expect(session.nextDeck == nil)
            #expect(session.actionError == "The database is locked.")
        }
    }

    // MARK: When next

    @Test("When next: the next learning card's time, or the new day's hour")
    func whenNextText() throws {
        let english = try bundle("en")
        let locale = Locale(identifier: "en_US")
        let utc = try #require(TimeZone(identifier: "UTC"))
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        let learning = WhenNext.learning(at: now.addingTimeInterval(7 * 60 + 20))
        #expect(learning.text(at: now, bundle: english, locale: locale, timeZone: utc) == "Next card in 8 min")
        #expect(WhenNext.learning(at: now.addingTimeInterval(45)).text(at: now, bundle: english, locale: locale, timeZone: utc)
            == "Next card in 45 sec")
        #expect(learning.remaining(at: now) == 440)
        #expect(learning.remaining(at: now.addingTimeInterval(600)) == 0)

        let newDay = WhenNext.newDay(hour: 4)
        #expect(newDay.text(at: now, bundle: english, locale: locale, timeZone: utc) == "New day starts at 4:00\u{202F}AM")
        #expect(newDay.remaining(at: now) == nil)
        let japanese = try bundle("ja")
        #expect(newDay.text(at: now, bundle: japanese, locale: Locale(identifier: "ja_JP"), timeZone: utc)
            == "新しい日は 4:00 に始まります")
        let chinese = try bundle("zh-Hans")
        #expect(learning.text(at: now, bundle: chinese, locale: Locale(identifier: "zh-Hans"), timeZone: utc)
            .hasPrefix("下一张卡片 8"))
    }

    @MainActor
    @Test("A session with a learning card later today says when it comes; otherwise when the day starts")
    func whenNextFromCollection() async throws {
        try await withTemporaryCollection { store in
            let english = try bundle("en")
            let empty = StudySessionModel(store: store, deckID: try await store.addDeck(named: "Empty"))
            await empty.start()
            let rollover = try await store.core.getPreferences().scheduling.rollover
            #expect(empty.state.finished?.whenNext == .newDay(hour: Int(rollover)))

            // Without learning ahead, Good on a new card leaves its next
            // learning step, 10 minutes away, for later today.
            try await store.updateSchedulingPreferences { $0.learnAheadSecs = 0 }
            let deck = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 1, toDeck: deck)
            let session = StudySessionModel(store: store, deckID: deck)
            await session.start()
            session.showAnswer()
            await session.answer(.good)

            let summary = try #require(session.state.finished)
            #expect(summary.reason == .learningLater)
            let remaining = try #require(summary.whenNext.remaining(at: .now))
            // Learning steps carry a little fuzz.
            #expect((540...800).contains(remaining), "\(remaining) seconds")
            #expect(summary.whenNext.text(bundle: english, locale: Locale(identifier: "en_US")).hasPrefix("Next card in "))
        }
    }

    // MARK: Session summary

    @Test("The share answered Good or Easy and the ratings' shares of the bar")
    func summaryMath() {
        var ratings = RatingBreakdown()
        #expect(ratings.goodOrEasyPercent == nil)
        #expect(ratings.shares.isEmpty)

        ratings[.again] = 1
        ratings[.hard] = 1
        ratings[.good] = 5
        ratings[.easy] = 1
        #expect(ratings.goodOrEasyPercent == 75)
        let shares = ratings.shares
        #expect(shares.map(\.rating) == [.again, .hard, .good, .easy])
        #expect(shares.map(\.share) == [0.125, 0.125, 0.625, 0.125])

        var twoThirds = RatingBreakdown()
        twoThirds[.again] = 1
        twoThirds[.good] = 2
        #expect(twoThirds.goodOrEasyPercent == 67)
        #expect(twoThirds.shares.map(\.rating) == [.again, .good], "Ratings not given are left out")
    }

    @Test("Daily limit and buried card lines")
    func limitText() throws {
        let english = try bundle("en")
        let locale = Locale(identifier: "en_US")
        #expect(DailyLimitReached(kind: .new, studied: 20, limit: 20).text(bundle: english, locale: locale)
            == "New card limit reached · 20 of 20")
        #expect(DailyLimitReached(kind: .review, studied: 200, limit: 200).text(bundle: english, locale: locale)
            == "Review limit reached · 200 of 200")
        #expect(String(localized: "\(3) buried Cards", bundle: english, locale: locale) == "3 buried Cards")
        #expect(String(localized: "\(1) buried Cards", bundle: english, locale: locale) == "1 buried Card")
        #expect(String(localized: "Studied unit for \(1) cards", bundle: english, locale: locale) == "card studied")
        #expect(String(localized: "Studied unit for \(4) cards", bundle: english, locale: locale) == "cards studied")
        #expect(String(localized: "Continue with \("Languages")", bundle: english, locale: locale) == "Continue with Languages")
        #expect(String(localized: "\("Geography") is done for today", bundle: english, locale: locale)
            == "Geography is done for today")
    }

    @MainActor
    @Test("A deck that reached its new card limit says so, with the limit")
    func dailyLimitFromCollection() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 22, toDeck: deck)
            let session = StudySessionModel(store: store, deckID: deck)
            await session.start()
            var answered = 0
            while session.state.question != nil, answered < 30 {
                session.showAnswer()
                await session.answer(.easy)
                answered += 1
            }
            let summary = try #require(session.state.finished)
            #expect(summary.reason == .dailyLimit)
            #expect(summary.dailyLimit == DailyLimitReached(kind: .new, studied: 20, limit: 20))
            #expect(summary.ratings.goodOrEasyPercent == 100)
        }
    }

    @MainActor
    @Test("With new cards waiting behind the review limit, the review limit is the one reached")
    func reviewLimitHoldsBackNewCards() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            try await store.makeDueToday(store.addBasicNotes(count: 2, toDeck: deck))
            try await store.addBasicNotes(count: 3, toDeck: deck)
            try await store.limitReviews(to: 1, inDeck: deck)

            let summary = try await studyToTheEnd(deck, in: store)

            #expect(summary.reason == .dailyLimit)
            // 0 of 20 new cards were studied, so that limit was not reached.
            #expect(summary.dailyLimit == DailyLimitReached(kind: .review, studied: 1, limit: 1))
        }
    }

    @MainActor
    @Test("New cards count toward the review limit, as the core counts them")
    func newCardsCountTowardTheReviewLimit() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            try await store.makeDueToday(store.addBasicNotes(count: 1, toDeck: deck))
            try await store.addBasicNotes(count: 3, toDeck: deck)
            try await store.limitReviews(to: 2, inDeck: deck)

            let summary = try await studyToTheEnd(deck, in: store)

            // One review and one new card.
            #expect(summary.reviewed == 2)
            #expect(summary.dailyLimit == DailyLimitReached(kind: .review, studied: 2, limit: 2))
        }
    }

    @MainActor
    @Test("A limit reached only in a child deck is not reported as the parent's")
    func childLimitIsNotTheParents() async throws {
        try await withTemporaryCollection { store in
            let child = try await store.addDeck(named: "Languages::Spanish")
            let parent = try await store.deckID(named: "Languages")
            try await store.addBasicNotes(count: 3, toDeck: child)
            var deck = try await store.core.getDeck(.with { $0.did = child })
            deck.normal.newLimit = 1
            try await store.modify(.updateDeck(deck))

            let summary = try await studyToTheEnd(parent, in: store)

            #expect(summary.reviewed == 1)
            #expect(summary.reason == .dailyLimit)
            #expect(summary.dailyLimit == nil)
        }
    }

    /// Answers Easy until the deck is finished for today.
    @MainActor
    private func studyToTheEnd(_ deck: Int64, in store: CollectionStore) async throws -> SessionSummary {
        let session = StudySessionModel(store: store, deckID: deck)
        await session.start()
        var answered = 0
        while session.state.question != nil {
            session.showAnswer()
            await session.answer(.easy)
            answered += 1
            try #require(answered < 10, "the session should end")
        }
        return try #require(session.state.finished)
    }

    @MainActor
    @Test("Buried cards are counted for Unbury")
    func buriedFromCollection() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            let cards = try await store.addBasicNotes(count: 3, toDeck: deck)
            try await store.modify(.buryOrSuspendCards(.with {
                $0.cardIds = cards
                $0.mode = .buryUser
            }))
            let session = StudySessionModel(store: store, deckID: deck)
            await session.start()
            let summary = try #require(session.state.finished)
            #expect(summary.reason == .buried)
            #expect(summary.buriedCount == 3)

            await session.unburyDeck()
            #expect(session.state.question != nil)
        }
    }

    @MainActor
    @Test("A finished filtered deck can be emptied")
    func emptyFilteredDeck() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            let cards = try await store.addBasicNotes(count: 1, toDeck: deck)
            let filtered = try await store.addFilteredDeck(named: "Cram", search: "deck:Spanish")
            let session = StudySessionModel(store: store, deckID: filtered)
            await session.start()
            session.showAnswer()
            await session.answer(.easy)
            #expect(session.state.finished?.isFiltered == true)

            await session.emptyFinishedFilteredDeck()
            let card = try await store.core.getCard(.with { $0.cid = cards[0] })
            #expect(card.deckID == deck)
        }
    }

    @Test("The deck's description is shown as plain text")
    func descriptionText() {
        #expect(FinishedText.plainText(fromHTML: "JLPT N3 <b>vocabulary</b><br>From &quot;Tango&quot; &amp; more")
            == "JLPT N3 vocabulary\nFrom \"Tango\" & more")
        #expect(FinishedText.plainText(fromHTML: "  ") == "")
    }
}

private extension CollectionStore {
    /// Gives a deck a review limit of its own.
    func limitReviews(to limit: UInt32, inDeck id: Int64) async throws {
        var deck = try await core.getDeck(.with { $0.did = id })
        deck.normal.reviewLimit = limit
        try await modify(.updateDeck(deck))
    }
}
