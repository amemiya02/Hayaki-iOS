import BrowseFeature
import CollectionStore
import CollectionTesting
import Foundation
import HayakiAppearance
import Testing

@Suite("Due labels")
struct DueLabelTests {
    let today = 400
    let now: Int64 = 1_765_800_000
    let english = Locale(identifier: "en")

    @Test("A card's queue and due date give its label and its signal color")
    func labels() {
        func label(queue: Int, type: Int, due: Int64) -> DueLabel {
            DueLabel(CardSchedule(queue: queue, type: type, due: due), daysElapsed: today, now: now)
        }
        // Review cards: relative to the collection's day.
        #expect(label(queue: 2, type: 2, due: 400) == DueLabel(kind: .review, timing: .today))
        #expect(label(queue: 2, type: 2, due: 403) == DueLabel(kind: .review, timing: .inDays(3)))
        #expect(label(queue: 2, type: 2, due: 395) == DueLabel(kind: .review, timing: .daysAgo(5)))
        // New cards, whatever their position.
        #expect(label(queue: 0, type: 0, due: 12) == DueLabel(kind: .new, timing: .none))
        // Learning: due at a time, or on a day.
        #expect(label(queue: 1, type: 1, due: now + 360) == DueLabel(kind: .learning, timing: .inSeconds(360)))
        #expect(label(queue: 1, type: 3, due: now - 60) == DueLabel(kind: .learning, timing: .today))
        #expect(label(queue: 3, type: 1, due: 402) == DueLabel(kind: .learning, timing: .inDays(2)))
        // Suspended and buried cards show their state, not a date.
        #expect(label(queue: -1, type: 2, due: 403) == DueLabel(kind: .suspended, timing: .none))
        #expect(label(queue: -1, type: 0, due: 3) == DueLabel(kind: .suspended, timing: .none))
        #expect(label(queue: -2, type: 2, due: 403) == DueLabel(kind: .buried, timing: .none))
        #expect(label(queue: -3, type: 2, due: 403) == DueLabel(kind: .buried, timing: .none))

        #expect(label(queue: 0, type: 0, due: 1).tone == .signal(.new))
        #expect(label(queue: 1, type: 1, due: now + 60).tone == .signal(.learning))
        #expect(label(queue: 2, type: 2, due: 400).tone == .signal(.due))
        #expect(label(queue: 2, type: 2, due: 390).tone == .signal(.due))
        #expect(label(queue: 2, type: 2, due: 410).tone == .secondary)
        #expect(label(queue: -1, type: 2, due: 410).tone == .tertiary)
        #expect(label(queue: -2, type: 2, due: 410).tone == .tertiary)
    }

    @Test("A card in a filtered deck shows the due date it keeps from its home deck")
    func filteredDeck() {
        let card = CardSchedule(queue: 2, type: 2, due: 401, originalDue: 410, originalDeckID: 7)
        #expect(DueLabel(card, daysElapsed: today, now: now) == DueLabel(kind: .review, timing: .inDays(10)))
    }

    @Test("A learning card in a filtered deck that doesn't reschedule shows its learning time")
    func filteredLearning() {
        // Anki puts every card of such a deck in the review queue.
        func label(type: Int, originalDue: Int64) -> DueLabel {
            DueLabel(
                CardSchedule(queue: 2, type: type, due: -99_999, originalDue: originalDue, originalDeckID: 7),
                daysElapsed: today, now: now
            )
        }
        #expect(label(type: 1, originalDue: now + 360) == DueLabel(kind: .learning, timing: .inSeconds(360)))
        #expect(label(type: 3, originalDue: now - 60) == DueLabel(kind: .learning, timing: .today))
        #expect(label(type: 1, originalDue: 402) == DueLabel(kind: .learning, timing: .inDays(2)))
    }

    @Test("A note shows its card due soonest, else New, else its state")
    func notes() {
        let review = CardSchedule(queue: 2, type: 2, due: 405)
        let overdue = CardSchedule(queue: 2, type: 2, due: 398)
        let new = CardSchedule(queue: 0, type: 0, due: 3)
        let suspended = CardSchedule(queue: -1, type: 2, due: 401)
        let buried = CardSchedule(queue: -2, type: 2, due: 401)
        #expect(DueLabel(note: [new, review, overdue], daysElapsed: today, now: now) == DueLabel(kind: .review, timing: .daysAgo(2)))
        #expect(DueLabel(note: [suspended, new], daysElapsed: today, now: now) == DueLabel(kind: .new, timing: .none))
        #expect(DueLabel(note: [suspended, buried], daysElapsed: today, now: now) == DueLabel(kind: .buried, timing: .none))
        #expect(DueLabel(note: [suspended], daysElapsed: today, now: now) == DueLabel(kind: .suspended, timing: .none))
        #expect(DueLabel(note: [], daysElapsed: today, now: now) == nil)
    }

    @Test("The label reads as a short relative date, never an ISO date, and is spoken in words")
    func text() {
        #expect(DueLabel(kind: .review, timing: .inDays(3)).text(locale: english) == "in 3d")
        #expect(DueLabel(kind: .review, timing: .inDays(3)).spokenText(locale: english) == "in 3 days")
        #expect(DueLabel(kind: .review, timing: .daysAgo(2)).text(locale: english) == "2d ago")
        #expect(DueLabel(kind: .learning, timing: .inSeconds(360)).text(locale: english) == "in 6m")
        #expect(DueLabel(kind: .review, timing: .today).text(locale: english) == "Today")
        #expect(DueLabel(kind: .new, timing: .none).text(locale: english) == "New")
        #expect(DueLabel(kind: .suspended, timing: .none).text(locale: english) == "Suspended")
        #expect(DueLabel(kind: .buried, timing: .none).text(locale: english) == "Buried")
        // Chinese and Japanese get their own relative forms.
        #expect(DueLabel(kind: .review, timing: .inDays(3)).text(locale: Locale(identifier: "zh-Hans")) == "3天后")
        #expect(DueLabel(kind: .review, timing: .inDays(3)).text(locale: Locale(identifier: "ja")) == "3日後")
        let label = DueLabel(kind: .review, timing: .inDays(45)).text(locale: english)
        #expect(label.wholeMatch(of: /\d{4}-\d{2}-\d{2}/) == nil)
    }
}

@MainActor
@Suite("Due labels in Browse rows", .timeLimit(.minutes(1)))
struct BrowseRowDueLabelTests {
    @Test("Each row is labeled from its card's queue and due date in the collection")
    func rowsAreLabeled() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            let new = try await store.addBasicCard(front: "a new", back: "1", inDeck: deck)
            let today = try await store.addBasicCard(front: "b today", back: "2", inDeck: deck)
            let later = try await store.addBasicCard(front: "c later", back: "3", inDeck: deck)
            let overdue = try await store.addBasicCard(front: "d overdue", back: "4", inDeck: deck)
            let suspended = try await store.addBasicCard(front: "e suspended", back: "5", inDeck: deck)
            try await store.makeDueToday([today])
            try await store.makeDue(inDays: 3, [later])
            try await store.makeOverdue(byDays: 4, [overdue])
            try await store.suspend([suspended])
            let model = CardBrowserModel(store: store)
            await model.search()
            for id in model.cardIDs { await model.loadRow(id) }

            #expect(model.row(for: new)?.dueLabel == DueLabel(kind: .new, timing: .none))
            #expect(model.row(for: today)?.dueLabel == DueLabel(kind: .review, timing: .today))
            #expect(model.row(for: later)?.dueLabel == DueLabel(kind: .review, timing: .inDays(3)))
            #expect(model.row(for: overdue)?.dueLabel == DueLabel(kind: .review, timing: .daysAgo(4)))
            #expect(model.row(for: suspended)?.dueLabel == DueLabel(kind: .suspended, timing: .none))
        }
    }

    @Test("A card answered Again is labeled as learning, due in minutes")
    func learningRow() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            try await store.addBasicCard(front: "perro", back: "dog", inDeck: deck)
            let card = try await store.answerNextCard(inDeck: deck, rating: .again)
            let model = CardBrowserModel(store: store)
            await model.search()
            await model.loadRow(card)

            let label = try #require(model.row(for: card)?.dueLabel)
            #expect(label.kind == .learning)
            #expect(label.tone == .signal(.learning))
            if case .inSeconds(let seconds) = label.timing {
                #expect(seconds > 0 && seconds <= 600)
            } else {
                Issue.record("Expected a time later today, got \(label.timing)")
            }
        }
    }

    @Test("A learning card keeps its label in a filtered deck that doesn't reschedule")
    func filteredLearningRow() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            try await store.addBasicCard(front: "perro", back: "dog", inDeck: deck)
            let card = try await store.answerNextCard(inDeck: deck, rating: .again)
            var filtered = try await store.core.getOrCreateFilteredDeck(.with { $0.did = 0 })
            filtered.name = "Cram"
            filtered.config.reschedule = false
            filtered.config.searchTerms = [.with {
                $0.search = "deck:Spanish"
                $0.limit = 100
            }]
            let request = filtered
            try await store.modify(.addOrUpdateFilteredDeck(request))
            #expect(try await store.core.getCard(.with { $0.cid = card }).originalDeckID == deck)

            let model = CardBrowserModel(store: store)
            await model.search()
            await model.loadRow(card)
            let label = try #require(model.row(for: card)?.dueLabel)
            #expect(label.kind == .learning)
            if case .inSeconds(let seconds) = label.timing {
                #expect(seconds > 0 && seconds <= 600)
            } else {
                Issue.record("Expected a time later today, got \(label.timing)")
            }
        }
    }

    @Test("In notes mode a row shows its note's soonest card")
    func noteRows() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            let cards = try await store.addNotes(
                ofType: "Basic (and reversed card)", fields: [["perro", "dog"]], toDeck: deck
            )
            let ids = try await store.cardIDs(matching: "perro")
            #expect(cards.count == 1)
            try await store.makeDue(inDays: 6, [ids[0]])
            try await store.makeDue(inDays: 2, [ids[1]])
            let model = CardBrowserModel(store: store)
            await model.setMode(.notes)
            let note = try #require(model.rowIDs.first)
            await model.loadRow(note)
            #expect(model.row(for: note)?.dueLabel == DueLabel(kind: .review, timing: .inDays(2)))
        }
    }

    @Test("Rows name the Card Template only once the list shows cards of several templates")
    func templateNames() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            try await store.addBasicCard(front: "gato", back: "cat", inDeck: deck)
            try await store.addNotes(ofType: "Basic (and reversed card)", fields: [["perro", "dog"]], toDeck: deck)
            let model = CardBrowserModel(store: store)
            model.searchText = "gato"
            await model.search()
            for id in model.cardIDs { await model.loadRow(id) }
            #expect(!model.showsTemplateNames)
            #expect(model.row(for: model.cardIDs[0])?.template == "Card 1")

            model.searchText = ""
            await model.search()
            for id in model.cardIDs { await model.loadRow(id) }
            #expect(model.showsTemplateNames)
        }
    }
}
