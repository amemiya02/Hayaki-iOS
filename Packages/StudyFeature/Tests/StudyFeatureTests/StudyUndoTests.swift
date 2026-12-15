import AnkiCore
import AnkiProto
import CollectionStore
import CollectionTesting
@testable import StudyFeature
import Testing

/// Undo inside a session never leaves the deck being studied.
@MainActor
@Suite("Undo stays in the deck being studied", .timeLimit(.minutes(1)))
struct StudyUndoTests {
    @Test("Right after Continue there is nothing to undo, though the last deck's rating came before")
    func notOfferedAfterContinue() async throws {
        try await withTemporaryCollection { store in
            let first = try await store.addDeck(named: "First")
            let second = try await store.addDeck(named: "Second")
            try await store.addBasicNotes(count: 1, toDeck: first)
            try await store.addBasicNotes(count: 1, toDeck: second)
            let finished = StudySessionModel(store: store, deckID: first)
            await finished.start()
            finished.showAnswer()
            await finished.answer(.easy)
            #expect(finished.state.finished != nil)
            #expect(finished.canUndo, "The rating can still be undone from the finished screen")

            let session = StudySessionModel(store: store, deckID: second)
            await session.start()

            #expect(!session.canUndo)
            #expect(await session.perform(.undo) == false)
            #expect(try await store.core.getCurrentDeck().id == second)
        }
    }

    @Test("Opening a deck from Decks offers no Undo for opening it, whether or not it was already the current deck")
    func notOfferedAfterOpeningADeck() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            let cards = try await store.addBasicNotes(count: 2, toDeck: deck)
            let opened = StudySessionModel(store: store, deckID: deck)
            await opened.start()
            #expect(!opened.canUndo)

            // Opened again: choosing the same deck adds no step of its own,
            // so the step from the first time is still the next to undo.
            let again = StudySessionModel(store: store, deckID: deck)
            await again.start()
            #expect(!again.canUndo)

            again.showAnswer()
            await again.answer(.easy)
            #expect(again.canUndo)
            await again.undo()

            #expect(again.state.question?.id == cards.first)
            #expect(!again.canUndo, "Only opening the deck is left to undo")
            #expect(again.canRedo)
            #expect(try await store.core.getCurrentDeck().id == deck)
        }
    }

    @Test("A rating from an earlier session over the same deck can still be undone")
    func earlierRatingInTheSameDeck() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            let cards = try await store.addBasicNotes(count: 2, toDeck: deck)
            let earlier = StudySessionModel(store: store, deckID: deck)
            await earlier.start()
            earlier.showAnswer()
            await earlier.answer(.easy)

            let session = StudySessionModel(store: store, deckID: deck)
            await session.start()
            #expect(session.canUndo)
            await session.undo()

            #expect(session.state.question?.id == cards.first)
            #expect(!session.canUndo)
        }
    }

    @Test("When undoing a step moves the core to another deck, the session goes back to its own, and that is not undone in turn")
    func undoThatChangesTheCurrentDeck() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let japanese = try await store.addDeck(named: "Japanese")
            let cards = try await store.addBasicNotes(count: 1, toDeck: spanish)
            try await store.addBasicNotes(count: 2, toDeck: japanese)
            let cram = try await store.addFilteredDeck(named: "Cram", search: "deck:Spanish")
            try await store.modify(.setCurrentDeck(.with { $0.did = japanese }))
            // Saving a filtered deck's options makes it the current deck.
            try await store.modify(.addOrUpdateFilteredDeck(store.core.getOrCreateFilteredDeck(.with { $0.did = cram })))
            let session = StudySessionModel(store: store, deckID: cram)
            await session.start()
            #expect(session.canUndo)

            await session.undo()

            #expect(try await store.core.getCurrentDeck().id == cram)
            #expect(session.state.question?.id == cards[0])
            #expect(session.counts.new == 1)
            #expect(!session.canUndo, "Undo must not take back the session's return to its deck")
            #expect(await session.perform(.undo) == false)
        }
    }

    @Test("Undoing the deck's own creation says the deck is gone, and Redo brings the session back")
    func undoThatRemovesTheDeck() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let cards = try await store.addBasicNotes(count: 1, toDeck: spanish)
            let cram = try await store.addFilteredDeck(named: "Cram", search: "deck:Spanish")
            let session = StudySessionModel(store: store, deckID: cram)
            await session.start()
            #expect(session.state.question?.id == cards[0])

            await session.undo()

            guard case .failed = session.state else {
                Issue.record("Expected the deck to be gone, got \(session.state)")
                return
            }
            #expect(session.actionError == nil)
            #expect(try await store.core.getCurrentDeck().id != cram)

            await session.redo()
            #expect(session.state.question?.id == cards[0])
            #expect(try await store.core.getCurrentDeck().id == cram)
        }
    }

    @Test("The core's name for choosing a deck is known in each of the app's languages", arguments: ["en", "zh-CN", "ja"])
    func deckSelectionName(language: String) async throws {
        try await withTemporaryCollection(language: language) { store in
            let deck = try await store.addDeck(named: "Spanish")
            try await store.modify(.setCurrentDeck(.with { $0.did = deck }))
            let name = try await store.core.getUndoStatus().undo
            #expect(!name.isEmpty)
            #expect(await store.core.deckSelectionStepName() == name)
        }
    }
}
