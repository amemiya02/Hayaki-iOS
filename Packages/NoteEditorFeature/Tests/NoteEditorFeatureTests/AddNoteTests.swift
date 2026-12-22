import AnkiCore
import AnkiProto
import CollectionStore
import CollectionTesting
import DecksFeature
import Foundation
import NoteEditorFeature
import Testing

@MainActor
@Suite("Adding a note", .timeLimit(.minutes(1)))
struct AddNoteTests {
    @Test("A new collection offers its stock note types and decks, starting with Basic in Default")
    func startsWithBasicInDefault() async throws {
        try await withTemporaryCollection { store in
            let model = NoteEditorModel(store: store)
            await model.load()

            #expect(model.state == .ready)
            #expect(model.notetypeName == "Basic")
            #expect(model.deckName == "Default")
            #expect(model.fields.map(\.name) == ["Front", "Back"])
            #expect(model.fields.map(\.text) == ["", ""])
            #expect(model.notetypes.map(\.name).contains("Cloze"))
            #expect(model.decks.map(\.name) == ["Default"])
        }
    }

    @Test("The collection can use the current deck instead of the last deck for the note type")
    func addsToCurrentDeckWhenPreferred() async throws {
        try await withTemporaryCollection { store in
            let historyDeck = try await store.addDeck(named: "Prior")
            let currentDeck = try await store.addDeck(named: "Current")
            let previous = NoteEditorModel(store: store)
            await previous.load()
            previous.selectDeck(historyDeck)
            previous.setText("Hola", ofField: 0)
            previous.setText("Hello", ofField: 1)
            #expect(await previous.add().cardCount == 1)
            try await store.modify(.setCurrentDeck(.with { $0.did = currentDeck }))

            try await store.modify(.setConfigBool(.with {
                $0.key = .addingDefaultsToCurrentDeck
                $0.value = true
            }))
            let editor = NoteEditorModel(store: store)
            await editor.load()
            #expect(editor.deckID == currentDeck)
        }
    }

    @Test("Clipboard images follow the collection’s PNG preference")
    func clipboardImageUsesPreferredFormat() async throws {
        try await withTemporaryCollection { store in
            let editor = NoteEditorModel(store: store)
            await editor.load()
            let gif = try #require(Data(base64Encoded: "R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"))
            try await editor.pasteImage(gif, intoField: 0)
            #expect(editor.fields[0].images.first?.hasSuffix(".gif") == true)

            try await store.modify(.setConfigBool(.with {
                $0.key = .pasteImagesAsPng
                $0.value = true
            }))
            try await editor.pasteImage(gif, intoField: 1)
            let name = try #require(editor.fields[1].images.first)
            #expect(name.hasSuffix(".png"))
            let file = editor.mediaFolder.appendingPathComponent(name)
            #expect(try Data(contentsOf: file).prefix(4) == Data([137, 80, 78, 71]))
        }
    }

    @Test("Image Occlusion is not offered, since its notes are not made of plain fields")
    func noImageOcclusion() async throws {
        try await withTemporaryCollection { store in
            let model = NoteEditorModel(store: store)
            await model.load()

            #expect(!model.notetypes.map(\.name).contains("Image Occlusion"))
        }
    }

    @Test("A basic note becomes one new card in the chosen deck, and the deck list counts it")
    func addBasicNote() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let deckList = DeckListModel(store: store)
            let shown = Task { await deckList.run() }
            defer { shown.cancel() }
            try await eventually("the deck list loaded") { deckList.state == .loaded }

            let model = NoteEditorModel(store: store)
            await model.load()
            model.selectDeck(spanish)
            model.setText("hola", ofField: 0)
            model.setText("hello", ofField: 1)

            let outcome = await model.add()

            #expect(outcome.cardCount == 1)
            let note = try await store.core.getNote(.with { $0.nid = outcome.noteID })
            #expect(note.fields == ["hola", "hello"])
            try await eventually("Spanish counts the new card") {
                deckList.decks.first { $0.name == "Spanish" }?.counts.new == 1
            }
        }
    }

    @Test("Text is stored as Anki stores typed text: special characters escaped, line breaks as <br>")
    func plainTextIsStoredAsHTML() async throws {
        try await withTemporaryCollection { store in
            let model = NoteEditorModel(store: store)
            await model.load()
            model.setText("a < b & c", ofField: 0)
            model.setText("line one\nline two", ofField: 1)

            let outcome = await model.add()

            let note = try await store.core.getNote(.with { $0.nid = outcome.noteID })
            #expect(note.fields == ["a &lt; b &amp; c", "line one<br>line two"])
        }
    }

    @Test func disabledHTMLReplacementPreservesLiteralLineBreaks() async throws {
        try await withTemporaryCollection { store in
            let editor = NoteEditorModel(store: store)
            await editor.load()
            editor.setText("Question", ofField: 0)
            editor.setText("first\nsecond", ofField: 1, replaceNewlines: false)
            editor.setText("first\nthird", ofField: 1, replaceNewlines: false)
            let result = await editor.add()
            let note = try await store.core.getNote(.with { $0.nid = result.noteID })
            #expect(note.fields[1] == "first\nthird")
        }
    }

    @Test("After adding, the fields are empty again while note type, deck and tags stay for the next note")
    func readyForTheNextNote() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let model = NoteEditorModel(store: store)
            await model.load()
            await model.selectNotetype(named: "Basic (and reversed card)")
            model.selectDeck(spanish)
            model.addTags("verbs")
            model.setText("comer", ofField: 0)
            model.setText("to eat", ofField: 1)

            let outcome = await model.add()

            #expect(outcome.cardCount == 2)
            #expect(model.fields.map(\.text) == ["", ""])
            #expect(model.notetypeName == "Basic (and reversed card)")
            #expect(model.deckName == "Spanish")
            #expect(model.tags == ["verbs"])
        }
    }

    @Test("Sticky fields carry their markup into the next note and stay pinned when the editor reopens")
    func repeatsStickyFields() async throws {
        try await withTemporaryCollection { store in
            let editor = NoteEditorModel(store: store)
            await editor.load()
            try await editor.setSticky(true, ofField: 1)
            editor.setText("primero", ofField: 0)
            editor.setMarkup("<i>Spanish</i>", ofField: 1)
            editor.addTags("language")

            #expect(await editor.add().cardCount == 1)
            #expect(editor.fields.map(\.content) == ["", "<i>Spanish</i>"])
            #expect(!editor.hasChanges)

            editor.setText("segundo", ofField: 0)
            let second = await editor.add()
            let note = try await store.core.getNote(.with { $0.nid = second.noteID })
            #expect(note.fields == ["segundo", "<i>Spanish</i>"])
            #expect(note.tags == ["language"])

            let reopened = NoteEditorModel(store: store)
            await reopened.load()
            #expect(reopened.isSticky(1))
            #expect(reopened.fields.map(\.content) == ["", ""])
        }
    }

    @Test("Opening the editor again starts with the note type and deck last used")
    func remembersLastNotetypeAndDeck() async throws {
        try await withTemporaryCollection { store in
            try await store.modify(.setConfigBool(.with {
                $0.key = .addingDefaultsToCurrentDeck
                $0.value = false
            }))
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.addDeck(named: "Geography")
            let first = NoteEditorModel(store: store)
            await first.load()
            await first.selectNotetype(named: "Basic (and reversed card)")
            first.selectDeck(spanish)
            first.setText("comer", ofField: 0)
            first.setText("to eat", ofField: 1)
            #expect(await first.add().cardCount == 2)

            let next = NoteEditorModel(store: store)
            await next.load()

            #expect(next.notetypeName == "Basic (and reversed card)")
            #expect(next.deckName == "Spanish")
            #expect(next.fields.map(\.name) == ["Front", "Back"])
        }
    }

    @Test("Choosing another note type shows its fields and keeps what was typed")
    func switchingNotetype() async throws {
        try await withTemporaryCollection { store in
            let model = NoteEditorModel(store: store)
            await model.load()
            model.setText("{{c1::Madrid}} is the capital of Spain", ofField: 0)

            await model.selectNotetype(named: "Cloze")

            #expect(model.notetypeName == "Cloze")
            #expect(model.fields.map(\.name) == ["Text", "Back Extra"])
            #expect(model.fields.map(\.text) == ["{{c1::Madrid}} is the capital of Spain", ""])
        }
    }

    @Test("A cloze note makes one card per cloze number")
    func addClozeNote() async throws {
        try await withTemporaryCollection { store in
            let model = NoteEditorModel(store: store)
            await model.load()
            await model.selectNotetype(named: "Cloze")
            model.setText("{{c1::Madrid}} is the capital of {{c2::Spain}}", ofField: 0)

            let outcome = await model.add()

            #expect(outcome.cardCount == 2)
        }
    }

    @Test("The cards are named after the note type's templates, or after the cloze numbers in use")
    func cardNames() async throws {
        try await withTemporaryCollection { store in
            let model = NoteEditorModel(store: store)
            await model.load()
            #expect(model.cardNames == ["Card 1"])

            await model.selectNotetype(named: "Basic (and reversed card)")
            #expect(model.cardNames == ["Card 1", "Card 2"])

            await model.selectNotetype(named: "Cloze")
            #expect(model.cardNames.isEmpty)
            model.setText("{{c3::Lima}} and {{c1::Quito}}, {{c1,2::Cusco}}", ofField: 0)
            #expect(model.cardNames == ["Card 1", "Card 2", "Card 3"])
        }
    }

    @Test("When the core cannot switch to another note type, the draft stays as it is")
    func failedNoteTypeChange() async throws {
        try await withTemporaryCollection { store in
            let model = NoteEditorModel(store: store)
            await model.load()
            let basic = model.notetypeID
            let reversed = try #require(model.notetypes.first { $0.name == "Basic (and reversed card)" })
            model.setText("gato", ofField: 0)
            model.setText("cat", ofField: 1)
            // Another device removed the type since the editor listed it.
            _ = try await store.core.removeNotetype(.with { $0.ntid = reversed.id })

            await #expect(throws: CoreError.self) { try await model.selectNotetype(reversed.id) }

            #expect(model.state == .ready)
            #expect(model.notetypeID == basic)
            #expect(model.fields.map(\.text) == ["gato", "cat"])
            #expect(await model.add().cardCount == 1)
        }
    }

    @Test("A note can be added once its first field has text")
    func firstFieldHasContent() async throws {
        try await withTemporaryCollection { store in
            let model = NoteEditorModel(store: store)
            await model.load()
            #expect(!model.firstFieldHasContent)

            model.setText("to have", ofField: 1)
            #expect(!model.firstFieldHasContent)
            model.setText("  \n", ofField: 0)
            #expect(!model.firstFieldHasContent)
            model.setText("tener", ofField: 0)
            #expect(model.firstFieldHasContent)

            model.setText("", ofField: 0)
            let gif = try #require(Data(base64Encoded: "R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"))
            try await model.attachImage(gif, toField: 0)
            #expect(model.firstFieldHasContent, "An image alone is enough")
        }
    }

    @Test("Undo takes the added note out again and gives back its text, with pinned fields kept")
    func undoAdding() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let model = NoteEditorModel(store: store)
            await model.load()
            model.selectDeck(spanish)
            try await model.setSticky(true, ofField: 1)
            model.setText("tener", ofField: 0)
            model.setText("to have", ofField: 1)
            model.addTags("verbs")

            let added = try #require(await model.add().addedNote)
            #expect(added.deckName == "Spanish")
            #expect(added.canUndo)
            #expect(model.fields.map(\.text) == ["", "to have"])
            #expect(try await store.noteCount() == 1)

            try await model.undoAdding(added)

            #expect(try await store.noteCount() == 0)
            #expect(model.fields.map(\.text) == ["tener", "to have"])
            #expect(model.tags == ["verbs"])
        }
    }

    @Test("Undo leaves what has been typed since alone")
    func undoKeepsNewDraft() async throws {
        try await withTemporaryCollection { store in
            let model = NoteEditorModel(store: store)
            await model.load()
            model.setText("tener", ofField: 0)
            let added = try #require(await model.add().addedNote)
            model.setText("hacer", ofField: 0)

            try await model.undoAdding(added)

            #expect(try await store.noteCount() == 0)
            #expect(model.fields[0].text == "hacer")
        }
    }

    @Test("Undo keeps the removed note's text to restore, and restoring keeps what it replaces")
    func undoKeepsRemovedText() async throws {
        try await withTemporaryCollection { store in
            let model = NoteEditorModel(store: store)
            await model.load()
            model.setText("tener", ofField: 0)
            model.setText("to have", ofField: 1)
            model.addTags("verbs")
            let added = try #require(await model.add().addedNote)
            model.setText("hacer", ofField: 0)
            try await model.undoAdding(added)
            #expect(model.keptText == .removedNote)

            try await model.restoreKeptText()
            #expect(model.fields.map(\.text) == ["tener", "to have"])
            #expect(model.tags == ["verbs"])
            #expect(model.keptText == .replacedDraft)

            try await model.restoreKeptText()
            #expect(model.fields.map(\.text) == ["hacer", ""])
            #expect(model.keptText == .replacedDraft)

            model.discardKeptText()
            #expect(model.keptText == nil)
            #expect(model.fields[0].text == "hacer")
        }
    }

    @Test("After the note type changed, undo keeps the removed note to restore with its own type and deck")
    func undoAfterChangingNoteType() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let model = NoteEditorModel(store: store)
            await model.load()
            model.selectDeck(spanish)
            model.setText("tener", ofField: 0)
            model.setText("to have", ofField: 1)
            model.addTags("verbs")
            let added = try #require(await model.add().addedNote)
            await model.selectNotetype(named: "Cloze")
            model.selectDeck(1)

            try await model.undoAdding(added)
            #expect(try await store.noteCount() == 0)
            #expect(model.notetypeName == "Cloze")
            #expect(model.keptText == .removedNote)

            try await model.restoreKeptText()
            #expect(model.notetypeName == "Basic")
            #expect(model.deckName == "Spanish")
            #expect(model.fields.map(\.text) == ["tener", "to have"])
            #expect(model.tags == ["verbs"])
            #expect(model.keptText == nil, "Nothing had been typed to keep")

            let again = try #require(await model.add().addedNote)
            let note = try await store.core.getNote(.with { $0.nid = again.noteID })
            #expect(note.fields == ["tener", "to have"])
        }
    }

    @Test("Each note undone keeps its own text, the latest offered first")
    func undoTwiceKeepsBothTexts() async throws {
        try await withTemporaryCollection { store in
            let model = NoteEditorModel(store: store)
            await model.load()
            for (word, next) in [("uno", "dos"), ("dos", "tres")] {
                model.setText(word, ofField: 0)
                let added = try #require(await model.add().addedNote)
                model.setText(next, ofField: 0)
                try await model.undoAdding(added)
            }
            model.setText("", ofField: 0)
            try await model.restoreKeptText()
            #expect(model.fields[0].text == "dos")
            model.setText("", ofField: 0)
            try await model.restoreKeptText()
            #expect(model.fields[0].text == "uno")
            #expect(model.keptText == nil)
        }
    }

    @Test("Undo is refused once something else has changed the collection")
    func undoAfterAnotherChange() async throws {
        try await withTemporaryCollection { store in
            let model = NoteEditorModel(store: store)
            await model.load()
            model.setText("tener", ofField: 0)
            let added = try #require(await model.add().addedNote)
            _ = try await store.addDeck(named: "Later")

            await #expect(throws: CoreError.self) { try await model.undoAdding(added) }

            #expect(try await store.noteCount() == 1)
        }
    }

    @Test("Tags are added (several at once, separated by spaces), not repeated, and can be removed")
    func tags() async throws {
        try await withTemporaryCollection { store in
            let model = NoteEditorModel(store: store)
            await model.load()

            model.addTags("verbs  spanish::grammar")
            model.addTags("Verbs food")
            #expect(model.tags == ["verbs", "spanish::grammar", "food"])

            model.removeTag("spanish::grammar")
            #expect(model.tags == ["verbs", "food"])

            model.setText("comer", ofField: 0)
            let outcome = await model.add()
            let note = try await store.core.getNote(.with { $0.nid = outcome.noteID })
            // The core keeps a note's tags sorted.
            #expect(note.tags == ["food", "verbs"])
        }
    }

    @Test("A note whose first field is empty is refused, and nothing is added")
    func emptyFirstField() async throws {
        try await withTemporaryCollection { store in
            let model = NoteEditorModel(store: store)
            await model.load()
            model.setText("   ", ofField: 0)
            model.setText("only the back", ofField: 1)

            #expect(await model.add() == .refused(.firstFieldEmpty))
            try #expect(await store.noteCount() == 0)
            #expect(model.fields.map(\.text) == ["   ", "only the back"])
        }
    }

    @Test("A duplicate note is reported, and added only when the learner confirms")
    func duplicate() async throws {
        try await withTemporaryCollection { store in
            let model = NoteEditorModel(store: store)
            await model.load()
            model.setText("hola", ofField: 0)
            #expect(await model.add().cardCount == 1)

            model.setText("hola", ofField: 0)
            model.setText("hi", ofField: 1)
            #expect(await model.add() == .needsConfirmation(.duplicate))
            try #expect(await store.noteCount() == 1)
            #expect(model.fields.map(\.text) == ["hola", "hi"])

            #expect(await model.add(confirming: .duplicate).cardCount == 1)
            try #expect(await store.noteCount() == 2)
        }
    }

    @Test("Cloze mistakes are reported: none in a cloze note, or one outside a cloze note type")
    func clozeChecks() async throws {
        try await withTemporaryCollection { store in
            let model = NoteEditorModel(store: store)
            await model.load()
            model.setText("{{c1::Madrid}}", ofField: 0)
            #expect(await model.add() == .refused(.clozeOutsideClozeNotetype))

            await model.selectNotetype(named: "Cloze")
            model.setText("Madrid", ofField: 0)
            #expect(await model.add() == .needsConfirmation(.noClozeDeletions))

            model.setText("Madrid", ofField: 0)
            model.setText("{{c1::Spain}}", ofField: 1)
            #expect(await model.add() == .refused(.clozeOutsideClozeField))
            try #expect(await store.noteCount() == 0)
        }
    }
}

extension NoteEditorModel {
    func selectNotetype(named name: String) async {
        guard let notetype = notetypes.first(where: { $0.name == name }) else {
            Issue.record("No note type named \(name)")
            return
        }
        do {
            try await selectNotetype(notetype.id)
        } catch {
            Issue.record(error)
        }
    }
}

extension AddOutcome {
    var addedNote: AddedNote? {
        guard case .added(let note) = self else { return nil }
        return note
    }

    var noteID: Int64 {
        if case .added(let note) = self { note.noteID } else { 0 }
    }

    /// The number of cards the added note made; nil if it was not added.
    var cardCount: Int? {
        if case .added(let note) = self { note.cardCount } else { nil }
    }
}

extension CollectionStore {
    func noteCount() async throws -> Int {
        try await core.searchNotes(.with { $0.search = "" }).ids.count
    }
}
