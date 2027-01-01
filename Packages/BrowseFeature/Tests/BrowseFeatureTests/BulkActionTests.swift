@testable import BrowseFeature
import CollectionStore
import CollectionTesting
import Foundation
import Testing

@MainActor
@Suite("Bulk actions", .timeLimit(.minutes(1)))
struct BulkActionTests {
    @Test("The learner can select several cards, or every card listed, and clear the selection")
    func selecting() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            let perro = try await store.addBasicCard(front: "perro", back: "dog", inDeck: deck)
            let gato = try await store.addBasicCard(front: "gato", back: "cat", inDeck: deck)
            let rojo = try await store.addBasicCard(front: "rojo", back: "red", inDeck: deck)
            let model = CardBrowserModel(store: store)
            await model.search()

            model.selection = [perro, gato]
            #expect(model.selection.count == 2)
            model.selectAll()
            #expect(model.selection == [perro, gato, rojo])
            model.clearSelection()
            #expect(model.selection.isEmpty)

            // A narrower search keeps only the selected cards it still lists.
            model.selectAll()
            model.searchText = "-rojo"
            await model.search()
            #expect(model.selection == [perro, gato])
        }
    }

    @Test("Suspending and unsuspending changes only the selected cards")
    func suspendAndUnsuspend() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            let perro = try await store.addBasicCard(front: "perro", back: "dog", inDeck: deck)
            let gato = try await store.addBasicCard(front: "gato", back: "cat", inDeck: deck)
            let rojo = try await store.addBasicCard(front: "rojo", back: "red", inDeck: deck)
            let model = CardBrowserModel(store: store)
            await model.search()

            model.selection = [perro, gato]
            await model.perform(.suspend)
            #expect(model.failure == nil)
            #expect(await model.shownMarks() == ["gato: suspended", "perro: suspended", "rojo: none"])
            #expect(model.completedAction?.action == .suspend)
            #expect(model.completedAction?.cardCount == 2)
            #expect(try await store.cardCount(matching: "is:suspended") == 2)

            model.selection = [perro, rojo]
            await model.perform(.unsuspend)
            #expect(await model.shownMarks() == ["gato: suspended", "perro: none", "rojo: none"])
            #expect(try await store.cardCount(matching: "is:suspended") == 1)
        }
    }

    @Test("Flagging sets one flag on the selected cards, and can take it off again")
    func flagging() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            let perro = try await store.addBasicCard(front: "perro", back: "dog", inDeck: deck)
            let gato = try await store.addBasicCard(front: "gato", back: "cat", inDeck: deck)
            try await store.addBasicCard(front: "rojo", back: "red", inDeck: deck)
            let model = CardBrowserModel(store: store)
            await model.search()

            model.selection = [perro, gato]
            await model.perform(.flag(.green))
            #expect(await model.shownMarks() == ["gato: green flag", "perro: green flag", "rojo: none"])

            // Another flag replaces it.
            model.selection = [gato]
            await model.perform(.flag(.purple))
            #expect(await model.shownMarks() == ["gato: purple flag", "perro: green flag", "rojo: none"])

            model.selection = [perro, gato]
            await model.perform(.flag(nil))
            #expect(await model.shownMarks() == ["gato: none", "perro: none", "rojo: none"])
        }
    }

    @Test("Moving puts the selected cards in another deck, which may be a subdeck; filtered decks are not offered")
    func moving() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let verbs = try await store.addDeck(named: "Spanish::Verbs")
            let perro = try await store.addBasicCard(front: "perro", back: "dog", inDeck: spanish)
            let gato = try await store.addBasicCard(front: "gato", back: "cat", inDeck: spanish)
            try await store.addBasicCard(front: "ser", back: "to be", inDeck: verbs)
            try await store.addFilteredDeck(named: "Cram", search: "ser")
            let model = CardBrowserModel(store: store)
            await model.search()
            await model.loadChoices()

            #expect(model.choices.decks.contains("Cram"))
            #expect(model.choices.moveDestinations.map(\.name) == ["Spanish", "Spanish::Verbs"])

            model.selection = [perro, gato]
            await model.perform(.move(toDeck: verbs))
            let moved = await model.shownRows()
            #expect(moved == [
                "gato | Spanish::Verbs",
                "perro | Spanish::Verbs",
                "ser | Cram (Spanish::Verbs)",
            ])
            #expect(model.completedAction?.cardCount == 2)
        }
    }

    @Test("Deleting asks first, saying how many notes and cards go, then deletes the notes of the selected cards")
    func deleting() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            // One note with two cards: front-to-back and back-to-front.
            try await store.addNotes(ofType: "Basic (and reversed card)", fields: [["casa", "house"]], toDeck: deck)
            let perro = try await store.addBasicCard(front: "perro", back: "dog", inDeck: deck)
            try await store.addBasicCard(front: "gato", back: "cat", inDeck: deck)
            let model = CardBrowserModel(store: store)
            await model.search()
            #expect(model.cardIDs.count == 4)
            let casaFront = try #require(try await store.cardIDs(matching: "front:casa card:1").first)

            model.selection = [casaFront, perro]
            let summary = try #require(await model.deletionSummary())
            // Deleting a card deletes its note, with the note's other cards.
            #expect(summary == DeletionSummary(noteCount: 2, cardCount: 3))

            await model.perform(.delete)
            #expect(model.failure == nil)
            #expect(await model.shownFronts() == ["gato"])
            #expect(model.selection.isEmpty)
            #expect(try await store.cardCount(matching: "") == 1)
            #expect(model.completedAction?.action == .delete)
            #expect(model.completedAction?.cardCount == 3)
        }
    }

    @Test("Each bulk action can be undone, bringing back the cards as they were")
    func undoing() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let other = try await store.addDeck(named: "Other")
            let perro = try await store.addBasicCard(front: "perro", back: "dog", inDeck: spanish)
            let gato = try await store.addBasicCard(front: "gato", back: "cat", inDeck: spanish)
            let model = CardBrowserModel(store: store)
            await model.search()
            let before = await model.shownMarksAndDecks()

            let actions: [BulkAction] = [.suspend, .flag(.red), .move(toDeck: other), .delete]
            for action in actions {
                model.selection = [perro, gato]
                await model.perform(action)
                #expect(await model.shownMarksAndDecks() != before, "\(action) changed nothing")
                // The core names the action, in its language.
                let name = try #require(model.completedAction?.undoName)
                #expect(!name.isEmpty)

                #expect(await model.undoLastAction())
                #expect(model.completedAction == nil)
                #expect(await model.shownMarksAndDecks() == before, "\(action) was not undone")
            }

            // Unsuspending is undone too.
            try await store.suspend([perro])
            await model.search()
            let suspended = await model.shownMarksAndDecks()
            model.selection = [perro]
            await model.perform(.unsuspend)
            #expect(await model.undoLastAction())
            #expect(await model.shownMarksAndDecks() == suspended)
        }
    }

    @Test("A link to another profile waits until the action is done")
    func holdsTheCollectionOpen() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 3, toDeck: deck)
            let model = CardBrowserModel(store: store)
            await model.search()
            model.selectAll()
            var wasHeld = false
            let watcher = Task {
                for await isHeld in Observations({ store.isEditing }) where isHeld {
                    wasHeld = true
                    return
                }
            }
            defer { watcher.cancel() }
            await Task.yield()

            await model.perform(.addTags("verb"))

            #expect(wasHeld)
            #expect(!store.isEditing)
        }
    }

    @Test("Undo leaves alone a later change made elsewhere")
    func undoAfterAnotherChange() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let perro = try await store.addBasicCard(front: "perro", back: "dog", inDeck: spanish)
            let model = CardBrowserModel(store: store)
            await model.search()

            model.selection = [perro]
            await model.perform(.suspend)
            // Something else is changed after the suspension.
            try await store.addDeck(named: "Geography")

            #expect(await model.undoLastAction() == false)
            #expect(model.completedAction == nil)
            #expect(try await store.deckNames().contains("Geography"))
            #expect(try await store.cardCount(matching: "is:suspended") == 1)
        }
    }

    @Test("An action on one row changes only that row, leaves the selection alone and can be undone")
    func actingOnOneRow() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            let perro = try await store.addBasicCard(front: "perro", back: "dog", inDeck: deck)
            let gato = try await store.addBasicCard(front: "gato", back: "cat", inDeck: deck)
            let rojo = try await store.addBasicCard(front: "rojo", back: "red", inDeck: deck)
            let model = CardBrowserModel(store: store)
            await model.search()
            model.selection = [gato, rojo]
            let before = await model.shownMarksAndDecks()

            for (action, mark) in [(BulkAction.flag(.blue), "blue flag"), (.suspend, "suspended")] {
                await model.perform(action, on: [perro])
                #expect(await model.shownMarks() == ["gato: none", "perro: \(mark)", "rojo: none"])
                #expect(model.completedAction?.cardCount == 1)
                #expect(model.selection == [gato, rojo])
                #expect(await model.undoLastAction())
                #expect(await model.shownMarksAndDecks() == before)
                #expect(model.selection == [gato, rojo])
            }

            #expect(await model.deletionSummary(of: [perro]) == DeletionSummary(noteCount: 1, cardCount: 1))
            await model.perform(.delete, on: [perro])
            #expect(await model.shownFronts() == ["gato", "rojo"])
            #expect(model.selection == [gato, rojo])
            #expect(await model.undoLastAction())
            #expect(await model.shownMarksAndDecks() == before)

            // A row that is no longer listed is left alone.
            model.searchText = "-perro"
            await model.search()
            await model.perform(.delete, on: [perro])
            #expect(try await store.cardCount(matching: "") == 3)
        }
    }

    @Test("A deletion asked for among cards deletes no note once Browse lists notes")
    func deletionKeepsItsMode() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            // Anki numbers cards and notes by the clock, each on its own, so
            // a card can have the number of another note.
            let fields = (0..<40).map { ["front \($0)", "back \($0)"] }
            try await store.addNotes(ofType: "Basic (and reversed card)", fields: fields, toDeck: deck)
            let notes = Set(try await store.core.searchNotes(.with { $0.search = "" }).ids)
            let shared = try #require(try await store.cardIDs(matching: "").first { notes.contains($0) })
            let model = CardBrowserModel(store: store)
            await model.search()
            let asked = model.mode
            #expect(await model.deletionSummary(of: [shared]) == DeletionSummary(noteCount: 1, cardCount: 2))

            // A sync can bring the other mode while the alert is open.
            await model.setMode(.notes)
            await model.perform(.delete, on: [shared], listedIn: asked)
            #expect(try await store.cardCount(matching: "") == 80)

            await model.setMode(.cards)
            await model.perform(.delete, on: [shared], listedIn: asked)
            #expect(try await store.cardCount(matching: "") == 78)
        }
    }

    @Test("A sync that switches Browse to notes takes the rows of cards away at once, so none is acted on as a note")
    func syncSwitchesTheMode() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            let fields = (0..<40).map { ["front \($0)", "back \($0)"] }
            try await store.addNotes(ofType: "Basic (and reversed card)", fields: fields, toDeck: deck)
            let shared = try #require(try await store.cardNumberedLikeAnotherNote())
            let model = CardBrowserModel(store: store)
            let running = Task { await model.run() }
            defer { running.cancel() }
            try await eventually(timeout: .seconds(20), "the cards listed") { model.state == .loaded && model.rowIDs.count == 80 }
            model.selection = [shared]

            // The learner taps Delete as soon as the mode has changed, which
            // is before the notes are found.
            let tap = Task {
                for await mode in Observations({ model.mode }) where mode == .notes { break }
                let listed = (rows: model.rowIDs, selection: model.selection)
                await model.perform(.delete, on: [shared])
                return listed
            }
            await Task.yield()
            _ = try await store.core.setConfigBool(.with {
                $0.key = .browserTableShowNotesMode
                $0.value = true
            })
            store.signal(.everything)

            let listed = await tap.value
            #expect(listed.rows.isEmpty)
            #expect(listed.selection.isEmpty)
            #expect(try await store.cardCount(matching: "") == 80)
            try await eventually(timeout: .seconds(20), "the notes listed") { model.state == .loaded && model.rowIDs.count == 40 }
        }
    }

    @Test("A menu left open on a card still means that card once Browse lists notes")
    func rowKeepsItsMode() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            let fields = (0..<40).map { ["front \($0)", "back \($0)"] }
            try await store.addNotes(ofType: "Basic (and reversed card)", fields: fields, toDeck: deck)
            let shared = try #require(try await store.cardNumberedLikeAnotherNote())
            let model = CardBrowserModel(store: store)
            await model.setMode(.notes)
            #expect(model.rowIDs.contains(shared))

            #expect(await model.cardID(forRow: shared, listedIn: .cards) == shared)
            #expect(await model.cardID(forRow: shared, listedIn: .notes) != shared)
            // No question about a deletion that would then not be done.
            #expect(await model.deletionSummary(of: [shared], listedIn: .cards) == nil)
            await model.perform(.suspend, on: [shared], listedIn: .cards)
            #expect(try await store.cardCount(matching: "is:suspended") == 0)
        }
    }

    @Test("Actions asked for while another one runs are all done, in the order they came")
    func actionsInTurn() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            let perro = try await store.addBasicCard(front: "perro", back: "dog", inDeck: deck)
            let gato = try await store.addBasicCard(front: "gato", back: "cat", inDeck: deck)
            let rojo = try await store.addBasicCard(front: "rojo", back: "red", inDeck: deck)
            let model = CardBrowserModel(store: store)
            await model.search()

            let actions: [(BulkAction, Int64)] = [
                (.flag(.red), perro), (.suspend, gato), (.delete, rojo), (.flag(.blue), perro), (.flag(.green), rojo),
            ]
            let tasks = actions.map { action, row in Task { await model.perform(action, on: [row]) } }
            for task in tasks { await task.value }

            #expect(await model.shownMarks() == ["gato: suspended", "perro: blue flag"])
            #expect(!model.isPerformingAction)
            // The last action found its card deleted, and left the offer to
            // undo the one before it.
            #expect(model.completedAction?.action == .flag(.blue))

            // An action that comes during an undo follows it.
            let undone = Task { await model.undoLastAction() }
            let suspended = Task { await model.perform(.suspend, on: [perro]) }
            #expect(await undone.value)
            await suspended.value
            #expect(try await store.cardCount(matching: "is:suspended") == 2)
            #expect(model.completedAction?.action == .suspend)
        }
    }

    @Test("A flagged card that is suspended counts as suspended; a note does once all its cards are")
    func suspendedFromTheQueue() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            try await store.addNotes(ofType: "Basic (and reversed card)", fields: [["casa", "house"]], toDeck: deck)
            let cards = try await store.cardIDs(matching: "casa").sorted()
            let model = CardBrowserModel(store: store)
            await model.search()
            await model.perform(.flag(.red), on: [cards[0]])
            await model.perform(.suspend, on: [cards[0]])
            for card in cards { await model.loadRow(card) }

            let flagged = try #require(model.row(for: cards[0]))
            #expect(flagged.flag == .red)
            #expect(flagged.isSuspended)
            #expect(try #require(model.row(for: cards[1])).isSuspended == false)

            await model.setMode(.notes)
            let note = try #require(model.rowIDs.first)
            await model.loadRow(note)
            #expect(try #require(model.row(for: note)).isSuspended == false)
            await model.perform(.suspend, on: [note])
            await model.loadRow(note)
            #expect(try #require(model.row(for: note)).isSuspended)
        }
    }

    @Test("The Suspend button offers Unsuspend only if every selected row is read and suspended")
    func suspendButton() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            let notes = try await store.addBasicNotes(count: CardBrowserModel.pageSize + 1, toDeck: deck)
            #expect(notes.count == CardBrowserModel.pageSize + 1)
            let model = CardBrowserModel(store: store)
            await model.search()
            #expect(model.selectionSuspendAction == .toggleSuspend)
            let cards = model.rowIDs
            await model.perform(.suspend, on: cards)

            // The first page is read, the last card is not.
            await model.loadRow(cards[0])
            model.selection = [cards[0], cards[1]]
            #expect(model.selectionSuspendAction == .unsuspend)
            model.selectAll()
            #expect(model.row(for: cards.last!) == nil)
            #expect(model.selectionSuspendAction == .toggleSuspend)

            await model.loadRow(cards.last!)
            #expect(model.selectionSuspendAction == .unsuspend)
            await model.perform(model.selectionSuspendAction)
            #expect(try await store.cardCount(matching: "is:suspended") == 0)

            await model.perform(.suspend, on: [cards[0]])
            await model.loadRow(cards[0])
            model.selection = [cards[0], cards[1]]
            #expect(model.selectionSuspendAction == .toggleSuspend)
        }
    }
}

private extension CollectionStore {
    /// A card that has the number of a note it does not belong to.
    func cardNumberedLikeAnotherNote() async throws -> Int64? {
        let notes = Set(try await core.searchNotes(.with { $0.search = "" }).ids)
        for card in try await cardIDs(matching: "") where notes.contains(card) {
            if try await core.getCard(.with { $0.cid = card }).noteID != card { return card }
        }
        return nil
    }
}

extension CardBrowserModel {
    /// Each listed card's front and mark, as a learner sees them.
    func shownMarks() async -> [String] {
        var lines: [String] = []
        for (id, front) in zip(cardIDs, await shownFronts()) {
            let mark = switch row(for: id)?.mark {
            case .none?: "none"
            case .suspended?: "suspended"
            case .buried?: "buried"
            case .marked?: "marked"
            case .flag(let flag)?: "\(flag) flag"
            case nil: "(not loaded)"
            }
            lines.append("\(front): \(mark)")
        }
        return lines
    }

    func shownMarksAndDecks() async -> [String] {
        let marks = await shownMarks()
        let rows = await shownRows()
        return zip(marks, rows).map { "\($0) | \($1)" }
    }
}
