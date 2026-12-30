@testable import BrowseFeature
import CollectionStore
import CollectionTesting
import Testing

@MainActor
@Suite("Browse preview", .timeLimit(.minutes(1)))
struct BrowserPreviewModelTests {
    @Test("Moving on keeps the shown card, without its actions, until the next one is read")
    func keepsTheShownCard() async throws {
        try await withPreview(cards: 3) { model, cards, _ in
            await model.load()
            model.goNext()
            #expect(model.shown?.showsAnswer == true)
            let first = try #require(model.shown)

            model.move(to: 1)
            #expect(model.shown?.cardID == cards[0])
            #expect(model.shown?.content == first.content)
            // Still the side that was showing: the other would play its audio.
            #expect(model.shown?.showsAnswer == true)
            #expect(model.current == nil)
            model.setShowsAnswer(false)
            #expect(model.shown?.showsAnswer == true)

            await model.load()
            #expect(model.current?.cardID == cards[1])
            #expect(model.shown?.content != first.content)
            #expect(model.shown?.showsAnswer == false)
        }
    }

    @Test("Ten cards in a row never take the card view away")
    func neverEmptyBetweenCards() async throws {
        try await withPreview(cards: 11) { model, _, _ in
            await model.load()
            var removals = 0
            for index in 1...10 {
                model.move(to: index)
                if model.shown == nil { removals += 1 }
                await model.load()
            }
            #expect(removals == 0)
        }
    }

    @Test("Of two quick moves only the last card is shown, also when it is the one left")
    func quickMoves() async throws {
        try await withPreview(cards: 3) { model, cards, _ in
            await model.load()
            model.goNext()
            model.goNext()
            let overtaken = Task { await model.load() }
            await Task.yield()
            model.goNext()
            await model.load()
            await overtaken.value
            #expect(model.current?.cardID == cards[2])

            model.goBack()
            let revision = model.revision
            model.move(to: 2)
            #expect(model.revision > revision, "The screen loads again")
            await model.load()
            #expect(model.current?.cardID == cards[2])
            #expect(model.current?.showsAnswer == false)
        }
    }

    @Test("Another selection beside the list replaces the card, and answer-only stays on")
    func anotherSelection() async throws {
        try await withPreview(cards: 2) { model, cards, _ in
            model.show([cards[0]])
            await model.load()
            model.toggleAnswerOnly()
            model.show([cards[1]])
            #expect(model.shown?.cardID == cards[0])
            await model.load()
            #expect(model.current?.cardID == cards[1])
            #expect(model.current?.showsAnswer == true)
            #expect(!model.canGoBack)
            #expect(!model.canGoNext)
        }
    }

    @Test("An edited card is read again on the same side, and a deleted one gives way to the next")
    func editing() async throws {
        try await withPreview(cards: 2) { model, cards, store in
            await model.load()
            model.goNext()
            let before = try #require(model.current)
            var note = try await store.core.getNote(.with { $0.nid = before.noteID })
            note.fields[0] = "changed"
            let edited = note
            try await store.modify(.updateNotes(.with { $0.notes = [edited] }))
            model.reload()
            #expect(model.current != nil)
            await model.load()
            #expect(model.current?.content.question.html.contains("changed") == true)
            #expect(model.current?.showsAnswer == true)

            model.remove([cards[0]])
            #expect(model.current == nil)
            await model.load()
            #expect(model.current?.cardID == cards[1])
            model.remove([cards[1]])
            #expect(model.cardIDs.isEmpty)
            #expect(model.shown == nil)
        }
    }

    @Test("A card that cannot be read says why, and the next one is still reached")
    func missingCard() async throws {
        try await withPreview(cards: 1) { model, cards, _ in
            model.show([1, cards[0]])
            await model.load()
            #expect(model.failure != nil)
            #expect(model.shown == nil)
            model.goNext()
            #expect(model.failure == nil)
            await model.load()
            #expect(model.current?.cardID == cards[0])
        }
    }

    private func withPreview(
        cards count: Int, _ body: @MainActor (BrowserPreviewModel, [Int64], CollectionStore) async throws -> Void
    ) async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Preview")
            let cards = try await store.addBasicNotes(count: count, toDeck: deck)
            try await body(BrowserPreviewModel(store: store, cardIDs: cards), cards, store)
        }
    }
}
