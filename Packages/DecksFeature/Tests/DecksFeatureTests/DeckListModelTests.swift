@testable import CollectionStore
import CollectionTesting
import DecksFeature
import Foundation
import Synchronization
import Testing

@MainActor
@Suite("Deck list", .timeLimit(.minutes(1)))
struct DeckListModelTests {
    @Test("A new collection shows only the Default deck, with nothing to study")
    func emptyCollection() async throws {
        try await withTemporaryCollection { store in
            let model = DeckListModel(store: store)
            await model.refresh()

            #expect(model.state == .loaded)
            #expect(model.outline == ["Default: 0 new, 0 learning, 0 due"])
        }
    }

    @Test("With an RWKV model that cannot be prepared, the decks are shown and the list does not keep refreshing itself", arguments: [true, false])
    func rwkvUnavailable(isDownloaded: Bool) async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 2, toDeck: spanish)
            let attempts = Mutex(0)
            store.rwkvPreparation.status = { _ in
                .with { $0.enabled = true; $0.state = isDownloaded ? .failed : .notPrepared }
            }
            store.rwkvPreparation.download = { _ in
                attempts.withLock { $0 += 1 }
                if !isDownloaded { throw URLError(.notConnectedToInternet) }
            }
            store.rwkvPreparation.start = { _ in .with { $0.enabled = true; $0.state = .failed } }

            let model = DeckListModel(store: store)
            let screen = Task { await model.run() }
            defer { screen.cancel() }
            try await eventually("the deck list read") { model.state != .loading }
            try await Task.sleep(for: .seconds(1))

            #expect(model.state == .loaded)
            #expect(model.outline.contains("Spanish: 2 new, 0 learning, 0 due"))
            #expect(attempts.withLock { $0 } <= 1)
        }
    }

    @Test("Decks are nested under their parents, each with today's new, learning and due counts")
    func nestedDecksWithCounts() async throws {
        try await withTemporaryCollection { store in
            let japanese = try await store.addDeck(named: "Languages::Japanese")
            let spanish = try await store.addDeck(named: "Languages::Spanish")
            let geography = try await store.addDeck(named: "Geography")
            // Japanese: three cards never studied.
            try await store.addBasicNotes(count: 3, toDeck: japanese)
            // Spanish: one card just failed, so it is in learning, and two
            // review cards due today.
            try await store.addBasicNotes(count: 1, toDeck: spanish)
            try await store.answerNextCard(inDeck: spanish, rating: .again)
            try await store.makeDueToday(store.addBasicNotes(count: 2, toDeck: spanish))
            // Geography: one new card, but it has been suspended.
            try await store.suspend(store.addBasicNotes(count: 1, toDeck: geography))

            let model = DeckListModel(store: store)
            await model.refresh()

            // The empty Default deck is hidden once other decks exist, as in Anki.
            #expect(model.outline == [
                "Geography: 0 new, 0 learning, 0 due",
                "Languages: 3 new, 1 learning, 2 due",
                "  Japanese: 3 new, 0 learning, 0 due",
                "  Spanish: 0 new, 1 learning, 2 due",
            ])
        }
    }

    @Test("While shown, the deck list updates itself after the collection changes")
    func refreshesAfterChanges() async throws {
        try await withTemporaryCollection { store in
            let model = DeckListModel(store: store)
            let shown = Task { await model.run() }
            defer { shown.cancel() }
            try await eventually("the deck list loaded") { model.state == .loaded }

            let spanish = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 2, toDeck: spanish)
            try await eventually("the new deck and its cards shown") {
                model.outline == ["Spanish: 2 new, 0 learning, 0 due"]
            }

            try await store.answerNextCard(inDeck: spanish, rating: .again)
            try await eventually("the studied card counted as learning") {
                model.outline == ["Spanish: 1 new, 1 learning, 0 due"]
            }
        }
    }

    @Test("While the reminders count the decks for the days ahead, the deck list does not wait between those counts")
    func refreshBesideReminderCounts() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 2, toDeck: spanish)
            // One call after another, as `ReminderSchedule` counts them, each
            // as slow as in a large collection.
            let counted = Mutex(0)
            let reminders = Task {
                while true {
                    try await store.core.inOneJob { _ in Thread.sleep(forTimeInterval: 0.05) }
                    try Task.checkCancellation()
                    counted.withLock { $0 += 1 }
                }
            }
            defer { reminders.cancel() }
            try await eventually("the reminders counting") { counted.withLock { $0 } > 0 }

            let model = DeckListModel(store: store)
            let before = counted.withLock { $0 }
            await model.refresh()
            let during = counted.withLock { $0 } - before

            #expect(model.outline == ["Spanish: 2 new, 0 learning, 0 due"])
            // The one under way when the refresh began, and at most the next.
            #expect(during <= 2)
        }
    }

    @Test("A deck collapsed in one window is collapsed in another window's deck list too")
    func collapsingReachesOtherLists() async throws {
        try await withTemporaryCollection { store in
            try await store.addDeck(named: "Languages::Spanish")
            let languages = try await store.deckID(named: "Languages")
            let window = DeckListModel(store: store)
            let other = DeckListModel(store: store)
            let shown = Task { await other.run() }
            defer { shown.cancel() }
            await window.refresh()
            try await window.setCollapsed(false, deck: languages)
            try await eventually("both decks listed") { other.rows.map(\.deck.name) == ["Languages", "Spanish"] }

            try await window.setCollapsed(true, deck: languages)
            try await eventually("the deck collapsed") { other.rows.map(\.deck.name) == ["Languages"] }
        }
    }

    @Test("The list has one row per deck: child decks follow an expanded parent, one level deeper, and hide under a collapsed one")
    func rowsFollowExpansion() async throws {
        try await withTemporaryCollection { store in
            let kanji = try await store.addDeck(named: "Languages::Japanese::Kanji")
            try await store.addDeck(named: "Geography")
            try await store.addBasicNotes(count: 1, toDeck: kanji)
            let languages = try await store.deckID(named: "Languages")
            let japanese = try await store.deckID(named: "Languages::Japanese")

            let model = DeckListModel(store: store)
            await model.refresh()
            try await model.setCollapsed(false, deck: languages)
            try await model.setCollapsed(false, deck: japanese)
            #expect(model.rows.map { "\($0.depth) \($0.deck.name)" } == [
                "0 Geography", "0 Languages", "1 Japanese", "2 Kanji",
            ])

            try await model.setCollapsed(true, deck: languages)
            #expect(model.rows.map(\.deck.name) == ["Geography", "Languages"])
            await model.refresh()
            #expect(model.rows.map(\.deck.name) == ["Geography", "Languages"])
        }
    }

    @Test("Only an empty Default deck means no decks; any deck of the learner's, or a card in Default, does not")
    func noDecks() async throws {
        try await withTemporaryCollection { store in
            let model = DeckListModel(store: store)
            // Not known yet, so no welcome flashes up while decks load.
            #expect(!model.hasNoDecks)
            await model.refresh()
            #expect(model.hasNoDecks)

            let spanish = try await store.addDeck(named: "Spanish")
            await model.refresh()
            #expect(!model.hasNoDecks)

            // Deleting the last deck brings the welcome back.
            try await store.modify(.removeDecks(.with { $0.dids = [spanish] }))
            await model.refresh()
            #expect(model.hasNoDecks)

            try await store.addDeck(named: "Default::Inside")
            await model.refresh()
            #expect(!model.hasNoDecks)
        }
        try await withTemporaryCollection { store in
            // Suspended cards still count: they are the learner's cards.
            try await store.suspend(store.addBasicNotes(count: 1, toDeck: store.deckID(named: "Default")))
            let model = DeckListModel(store: store)
            await model.refresh()
            #expect(!model.hasNoDecks)
        }
    }

    @Test("After a package is imported, the shown deck list updates without a restart")
    func refreshesAfterImport() async throws {
        try await withTemporaryCollection { store in
            let model = DeckListModel(store: store)
            let shown = Task { await model.run() }
            defer { shown.cancel() }
            try await eventually("the deck list loaded") { model.state == .loaded }

            try await store.importFixture(.basicDeck)
            try await eventually("the imported decks shown") {
                model.outline.first?.hasPrefix("Languages:") == true
            }

            try await store.importFixture(.collection)
            try await eventually("the replacing collection's decks shown") {
                model.outline.map { $0.components(separatedBy: ":").first ?? "" }
                    == ["Geography", "Languages", "  Spanish", "Vocabulary"]
            }
        }
    }
}

extension DeckListModel {
    /// The deck list as a learner reads it, one line per deck, children
    /// indented under their parent.
    var outline: [String] {
        func lines(_ decks: [DeckNode], depth: Int) -> [String] {
            decks.flatMap { deck in
                let line = String(repeating: "  ", count: depth)
                    + "\(deck.name): \(deck.counts.new) new, \(deck.counts.learning) learning, \(deck.counts.due) due"
                return [line] + lines(deck.children, depth: depth + 1)
            }
        }
        return lines(decks, depth: 0)
    }
}
