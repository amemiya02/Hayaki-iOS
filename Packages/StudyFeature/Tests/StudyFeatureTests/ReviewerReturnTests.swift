import AnkiCore
import AnkiProto
import CollectionStore
import CollectionTesting
import Foundation
import Observation
@testable import StudyFeature
import Testing

@MainActor
@Suite("Returning to the reviewer", .timeLimit(.minutes(1)))
struct ReviewerReturnTests {
    @Test("Returning from another screen preserves the answer until an external change removes its card")
    func refreshesQueueAfterExternalChanges() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Reviewer")
            try await store.addBasicNotes(count: 2, toDeck: deck)
            let model = StudySessionModel(store: store, deckID: deck)
            await model.start()
            let first = try #require(model.state.question)
            model.showAnswer()

            await model.refreshAfterExternalChanges()
            #expect(model.state.answer?.id == first.id)
            #expect(model.counts.new == 2)

            try await store.suspend([first.id])
            await model.refreshAfterExternalChanges()

            #expect(model.state.question?.id != nil)
            #expect(model.state.question?.id != first.id)
            #expect(model.counts.new == 1)
        }
    }

    @Test("When a sync brings a review of the shown card, the session goes on with the next one")
    func syncedReviewOfTheShownCard() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Reviewer")
            try await store.addBasicNotes(count: 2, toDeck: deck)
            let model = StudySessionModel(store: store, deckID: deck)
            let screen = Task { await model.run() }
            defer { screen.cancel() }
            try await eventually("a card shown") { model.state.question != nil }
            let first = try #require(model.state.question)
            model.showAnswer()

            try await store.reviewOnAnotherDevice(first.id)
            store.signal(.everything)
            try await eventually("the next card shown") {
                model.state.question.map { $0.id != first.id } == true && !model.isBusy
            }

            model.showAnswer()
            await model.answer(.easy)
            #expect(model.reviewedCount == 1)
            #expect(model.state.finished != nil)
        }
    }

    @Test("A sync that ends while a rating is being saved is followed once the rating is saved")
    func syncDuringAnAnswer() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Reviewer")
            try await store.addBasicNotes(count: 2, toDeck: deck)
            let model = StudySessionModel(store: store, deckID: deck)
            let screen = Task { await model.run() }
            defer { screen.cancel() }
            try await eventually("a card shown") { model.state.question != nil }
            #expect(model.currentDeckName == "Reviewer")
            model.showAnswer()

            // The sync renamed the deck, whose options the session remembers.
            _ = try await store.core.renameDeck(.with { $0.deckID = deck; $0.newName = "Renamed" })
            withObservationTracking { _ = model.isAnswering } onChange: { store.signal(.everything) }
            await model.answer(.easy)

            #expect(model.reviewedCount == 1)
            try await eventually("the new name shown") { model.currentDeckName == "Renamed" }
            #expect(model.state.question != nil)
        }
    }
}

private extension CollectionStore {
    /// Reviews a card as a sync brings it: the core has the review, and the
    /// study session has not heard of it.
    func reviewOnAnotherDevice(_ cardID: Int64) async throws {
        let states = try await core.getSchedulingStates(.with { $0.cid = cardID })
        _ = try await core.answerCard(.with {
            $0.cardID = cardID
            $0.currentState = states.current
            $0.newState = states.easy
            $0.rating = .easy
            $0.answeredAtMillis = Int64(Date().timeIntervalSince1970 * 1000)
            $0.millisecondsTaken = 1000
        })
    }
}
