import BrowseFeature
import CollectionStore
import CollectionTesting
import Foundation
import Testing

@MainActor
@Suite("Browse rows", .timeLimit(.minutes(1)))
struct BrowseRowTests {
    @Test("A row shows the sort field, the answer, the deck and the due date, whatever columns are shown")
    func rowsSummarizeTheCard() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let gato = try await store.addBasicCard(front: "gato", back: "cat", inDeck: spanish)

            let model = CardBrowserModel(store: store)
            await model.search()
            await model.setColumns(["template", "noteTags"])
            await model.loadRow(gato)

            let row = try #require(model.row(for: gato))
            #expect(row.displayText(for: "noteFld", showsMediaFilenames: false) == "gato")
            #expect(row.answer == "cat")
            #expect(row.deck == "Spanish")
            // A new card's due column shows its position in the new queue;
            // the row shows its state instead.
            #expect(!row.due.isEmpty)
            #expect(row.dueLabel == DueLabel(kind: .new, timing: .none))
            // The other shown columns stay available as details, without
            // repeating the sort field, answer, deck or due date. The Card
            // Template is part of the second line in cards mode.
            #expect(row.detailColumns(model.visibleColumns).map(\.id) == ["noteTags"])
            #expect(row.detailColumns(model.visibleColumns, cardsMode: false).map(\.id) == ["template", "noteTags"])
        }
    }

    @Test("Shown columns that the summary already covers are not repeated as details")
    func detailsSkipTheSummary() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let gato = try await store.addBasicCard(front: "gato", back: "cat", inDeck: spanish)

            let model = CardBrowserModel(store: store)
            await model.search()
            // The default columns: sort field, card, due and deck.
            await model.loadRow(gato)

            // Two lines: nothing left over as details.
            let row = try #require(model.row(for: gato))
            #expect(row.detailColumns(model.visibleColumns).isEmpty)
            #expect(row.template == "Card 1")
        }
    }

    @Test("A row tells whether its card is flagged or suspended")
    func flaggedAndSuspendedRows() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let gato = try await store.addBasicCard(front: "gato", back: "cat", inDeck: spanish)
            let perro = try await store.addBasicCard(front: "perro", back: "dog", inDeck: spanish)
            let model = CardBrowserModel(store: store)
            await model.search()

            model.selection = [gato]
            await model.perform(.flag(.green))
            try await store.suspend([perro])
            await model.search()
            await model.loadRow(gato)
            await model.loadRow(perro)

            #expect(model.row(for: gato)?.flag == .green)
            #expect(model.row(for: gato)?.isDimmed == false)
            #expect(model.row(for: perro)?.flag == nil)
            #expect(model.row(for: perro)?.isDimmed == true)
        }
    }

    @Test("The answer preview is one tidy line, and empty when it only repeats the sort field")
    func answerPreview() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let sun = try await store.addBasicCard(front: "el sol", back: "the sun<br><br>star [sound:sol.mp3] ", inDeck: spanish)
            let repeated = try await store.addBasicCard(front: "no", back: "no", inDeck: spanish)
            let model = CardBrowserModel(store: store)
            await model.search()
            await model.loadRow(sun)
            await model.loadRow(repeated)

            #expect(model.row(for: sun)?.answerPreview(showsMediaFilenames: false) == "the sun star")
            #expect(model.row(for: repeated)?.answerPreview(showsMediaFilenames: false) == "")
        }
    }

    @Test("Dates in detail columns are shown in the learner's locale, never as ISO dates")
    func localizedDates() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let gato = try await store.addBasicCard(front: "gato", back: "cat", inDeck: spanish)
            let model = CardBrowserModel(store: store)
            await model.search()
            await model.setColumns(["noteFld", "noteCrt"])
            await model.loadRow(gato)

            let row = try #require(model.row(for: gato))
            let raw = try #require(row.cells["noteCrt"])
            #expect(raw.wholeMatch(of: /\d{4}-\d{2}-\d{2}.*/) != nil)
            let shown = row.displayText(for: "noteCrt", showsMediaFilenames: false, locale: Locale(identifier: "en_US"))
            #expect(shown.wholeMatch(of: /\d{4}-\d{2}-\d{2}.*/) == nil)
            #expect(shown.contains(String(Calendar.current.component(.year, from: .now))))
        }
    }
}
