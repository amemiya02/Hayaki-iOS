@testable import BrowseFeature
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

    @Test("The two lines name the Deck by its last name, unless the list is of that very Deck, and VoiceOver by its full name")
    func deckInTheSummary() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let verbs = try await store.addDeck(named: "Spanish::Verbs")
            let perro = try await store.addBasicCard(front: "perro", back: "dog", inDeck: spanish)
            let ser = try await store.addBasicCard(front: "ser", back: "to be", inDeck: verbs)
            let model = CardBrowserModel(store: store)
            await model.search()
            await model.loadChoices()

            #expect(try await model.summary(of: perro).place == ["Spanish"])
            #expect(try await model.summary(of: ser).place == ["Verbs"])
            #expect(try await model.summary(of: ser).spoken == "ser, to be, Spanish::Verbs")

            // The search takes in the subdeck, whose cards still say so.
            await model.chooseDeck("Spanish")
            #expect(try await model.summary(of: perro).place == [])
            #expect(try await model.summary(of: perro).spoken == "perro, dog, Spanish")
            #expect(try await model.summary(of: ser).place == ["Verbs"])

            // Until the learner searches, the list is still of that deck.
            model.searchText = ""
            #expect(try await model.summary(of: perro).place == [])
            model.searchText = "-deck:Spanish or perro"
            await model.search()
            #expect(try await model.summary(of: perro).place == ["Spanish"])
        }
    }

    @Test("Decks with the same last name are told apart by the decks above them")
    func deckNames() {
        #expect(BrowserChoices.shortNames(of: [
            "Spanish", "Spanish::Verbs", "French", "French::Verbs", "French::Verbs::Past", "Verbs",
            "A::X::L", "B::X::L", "Medicine::Heart",
        ]) == [
            "Spanish": "Spanish", "Spanish::Verbs": "Spanish › Verbs",
            "French": "French", "French::Verbs": "French › Verbs", "French::Verbs::Past": "Past", "Verbs": "Verbs",
            "A::X::L": "A › X › L", "B::X::L": "B › X › L", "Medicine::Heart": "Heart",
        ])
    }

    @Test("Sibling cards are told apart by their Card Template, also in the Deck the list is of")
    func templateInTheSummary() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            try await store.addNotes(ofType: "Basic (and reversed card)", fields: [["casa", "house"]], toDeck: deck)
            let cards = try await store.cardIDs(matching: "casa").sorted()
            #expect(cards.count == 2)
            let model = CardBrowserModel(store: store)
            await model.search()
            await model.loadChoices()
            await model.loadRow(cards[0])
            #expect(model.showsTemplateNames)
            #expect(try await model.summary(of: cards[0]).place == ["Spanish", "Card 1"])

            await model.chooseDeck("Spanish")
            #expect(try await model.summary(of: cards[0]).place == ["Card 1"])
            #expect(try await model.summary(of: cards[1]).place == ["Card 2"])
        }
    }

    @Test("The two lines show math without its markup; the card's text and its search keep it")
    func mathInTheSummary() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Chemistry")
            let front = #"\(\mathrm{pH}\) of blood"#
            let card = try await store.addBasicCard(front: front, back: #"\[ 7.35 \text{ to } 7.45 \]"#, inDeck: deck)
            let model = CardBrowserModel(store: store)
            await model.search()

            let summary = try await model.summary(of: card)
            #expect(summary.front == "pH of blood")
            #expect(summary.answer == "7.35 to 7.45")
            #expect(model.row(for: card)?.displayText(for: "noteFld", showsMediaFilenames: false) == front)
            #expect(model.row(for: card)?.question == front)
        }
    }

    @Test("Only what is between math marks changes", arguments: [
        (#"\(\mathrm{pH} = \mathrm{p}K_a + \log_{10}\frac{[\mathrm{A^-}]}{[\mathrm{HA}]}\)"#, #"pH = pK_a + \log_{10}\frac{[A^-]}{[HA]}"#),
        (#"\(a\) and \[b\]"#, "a and b"),
        // The braces of what is inside a command stay, and only its own go.
        (#"\(\mathrm{Ca^{2+}}\) channel"#, "Ca^{2+} channel"),
        (#"\(\mathrm{CO_{2}}\), \(\mathrm{SO_4^{2-}}\)"#, "CO_{2}, SO_4^{2-}"),
        (#"\(\mathrm{x_{a_{b_{c}}}} + \mathrm{p\text{H}}\)"#, "x_{a_{b_{c}}} + pH"),
        (#"\(\text{the set \{1\}} \subset \textbf{N}\)"#, #"the set \{1\} \subset \textbf{N}"#),
        (#"\(\frac{\mathrm{a}{b}\)"#, #"\frac{a{b}"#),
        (#"\(a} \mathrm{b}\)"#, "a} b"),
        (#"C:\text{x} \(open"#, #"C:\text{x} \(open"#),
        ("f(x) = [1]", "f(x) = [1]"),
    ])
    func plainMath(text: String, plain: String) {
        #expect(CardRow.plainMath(in: text) == plain)
    }

    @Test("Math is found in any text where this pattern finds it")
    nonisolated func plainMathOfRandomText() {
        let pattern = /\\\((.*?)\\\)|\\\[(.*?)\\\]/.dotMatchesNewlines()
        let parts = [
            #"\("#, #"\)"#, #"\["#, #"\]"#, #"\("#, #"\)"#, #"\mathrm{"#, #"\text{"#, "\\", "(", ")", "[", "]", "{", "}",
            "a", " ", "\n", "\r\n", "\u{301}", "\u{200D}", "🔉", "好",
        ]
        var random = RepeatableRandom()
        for _ in 0..<5000 {
            let text = (0..<Int.random(in: 0...16, using: &random)).map { _ in parts.randomElement(using: &random)! }.joined()
            let plain = text.replacing(pattern) { math in
                CardRow.withoutTextCommands(math.1 ?? math.2 ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            }
            #expect(CardRow.plainMath(in: text) == plain, "\(text.debugDescription)")
        }
    }

    @Test("A long text with many math marks that are never closed takes no longer than one with few")
    nonisolated func plainMathOfUnclosedMarks() {
        func time(marks: Int) -> Duration {
            let text = String(repeating: #"\( "# + String(repeating: "word ", count: 40_000 / marks), count: marks)
            return (0..<3).map { _ in
                ContinuousClock().measure { #expect(CardRow.plainMath(in: text) == text) }
            }.min()!
        }
        #expect(time(marks: 100) < time(marks: 2) * 8)
    }

    @Test("A long answer leaves the Deck and the Card Template in sight, and room that they do not need is the answer's")
    func sharedLine() {
        // All of it fits.
        #expect(SharedLine.widths([100, 80, 40], in: 220) == [100, 80, 40])
        // A long answer: the others keep their width while it is under 45 percent.
        #expect(SharedLine.widths([500, 40, 20], in: 200) == [140, 40, 20])
        // A long Deck as well: 45 percent of what the template leaves.
        #expect(SharedLine.widths([500, 300, 20], in: 200) == [99, 81, 20])
        #expect(SharedLine.widths([500, 300], in: 200) == [110, 90])
        // A short answer gives its room to a long Deck.
        #expect(SharedLine.widths([30, 300], in: 200) == [30, 170])
        #expect(SharedLine.widths([300], in: 200) == [200])
    }
}

/// The same numbers in every run (SplitMix64).
private struct RepeatableRandom: RandomNumberGenerator {
    private var state: UInt64 = 20_270_101

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var number = state
        number = (number ^ (number >> 30)) &* 0xBF58_476D_1CE4_E5B9
        number = (number ^ (number >> 27)) &* 0x94D0_49BB_1331_11EB
        return number ^ (number >> 31)
    }
}

private extension CardBrowserModel {
    /// The text of a card's row, as `CardRowView` asks for it.
    func summary(of cardID: Int64) async throws -> CardRow.Summary {
        await loadRow(cardID)
        return try #require(row(for: cardID)).summary(
            showsMediaFilenames: false, showsTemplate: showsTemplateNames, searchedDeck: searchedDeck, deckNames: deckNames
        )
    }
}
