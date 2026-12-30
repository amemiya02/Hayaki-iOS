import AnkiCore
import AnkiProto
import CollectionStore
import CollectionTesting
@testable import DecksFeature
import Foundation
import StudyFeature
import Testing

@MainActor
@Suite("Today strip and Study action", .timeLimit(.minutes(1)))
struct TodaySummaryTests {
    @Test("Today's totals add up the top-level decks without counting subdecks twice")
    func totalsMatchTheDeckTree() async throws {
        try await withTemporaryCollection { store in
            let japanese = try await store.addDeck(named: "Languages::Japanese")
            let spanish = try await store.addDeck(named: "Languages::Spanish")
            let geography = try await store.addDeck(named: "Geography")
            try await store.addBasicNotes(count: 3, toDeck: japanese)
            try await store.addBasicNotes(count: 1, toDeck: spanish)
            try await store.answerNextCard(inDeck: spanish, rating: .again)
            try await store.makeDueToday(store.addBasicNotes(count: 2, toDeck: spanish))
            try await store.addBasicNotes(count: 4, toDeck: geography)

            let model = DeckListModel(store: store)
            await model.refresh()

            #expect(model.today == DeckCounts(new: 7, learning: 1, due: 2))
            #expect(model.dueToday == 10)
            let summary = model.summary
            #expect(summary.counts == DeckCounts(new: 7, learning: 1, due: 2))
            #expect(summary.remaining == 10)
            #expect(summary.studied == 1)
            #expect(!summary.isCaughtUp)
            #expect(!summary.isHidden)
            #expect(summary.next == nil)
        }
    }

    @Test("Today's answers are the ones the core's statistics count: from the start of the study day, without manual rescheduling")
    func answersMatchTheStatistics() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let cards = try await store.addBasicNotes(count: 2, toDeck: spanish)
            try await store.answerNextCard(inDeck: spanish, rating: .again)
            let nextDayAt = try await store.core.schedTimingToday().nextDayAt
            let dayStart = (nextDayAt - 86_400) * 1000

            // One review of every kind, then one at the day's first
            // millisecond, one just before it, and one of a deleted card.
            for kind in 0...5 {
                try await store.addReview(at: dayStart + 1000 + Int64(kind), ofCard: cards[0], kind: kind)
            }
            try await store.addReview(at: dayStart, ofCard: cards[0], kind: 1)
            try await store.addReview(at: dayStart - 1, ofCard: cards[0], kind: 1)
            try await store.addReview(at: dayStart + 2000, ofCard: 1, kind: 1)

            let statistics = try await store.core.graphs(.with { $0.days = 1 }).today.answerCount
            let answers = try await store.core.inOneJob { core throws(CoreError) in
                try core.answersToday(nextDayAt: nextDayAt)
            }
            #expect(answers == Int(statistics))
            #expect(answers == 7)

            let model = DeckListModel(store: store)
            await model.refresh()
            #expect(model.studiedToday == 7)
        }
    }

    @Test("Without history, the minutes left assume 20 seconds a card, as Android does")
    func minutesWithoutHistory() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            // 25 new cards; the default limit of 20 a day leaves 20 for today.
            try await store.addBasicNotes(count: 25, toDeck: spanish)

            let model = DeckListModel(store: store)
            await model.refresh()

            #expect(model.summary.counts == DeckCounts(new: 20, learning: 0, due: 0))
            // 20 × 20 s = 6.7 min.
            #expect(model.summary.minutes == 7)
        }
    }

    @Test("The minutes left follow how long answers took over the last ten days")
    func minutesFromHistory() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 25, toDeck: spanish)
            // Answered in 3 s, correctly.
            try await store.answerNextCard(inDeck: spanish, rating: .easy)

            let model = DeckListModel(store: store)
            await model.refresh()

            #expect(model.summary.counts == DeckCounts(new: 19, learning: 0, due: 0))
            // 19 × 3 s is under a minute, and a few cards still show "about 1 min".
            #expect(model.summary.minutes == 1)
        }
    }

    @Test("With nothing studied today and nothing left, the strip hides")
    func hiddenWithoutWork() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")

            let model = DeckListModel(store: store)
            await model.refresh()
            #expect(model.summary.isHidden)
            #expect(model.summary.minutes == nil)

            try await store.addBasicNotes(count: 2, toDeck: spanish)
            await model.refresh()
            #expect(!model.summary.isHidden)
            #expect(model.summary.studied == 0)
        }
    }

    @Test("Once everything is studied, the strip stays, caught up, and says the next cards come tomorrow")
    func caughtUpUntilTomorrow() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 2, toDeck: spanish)
            try await store.answerNextCard(inDeck: spanish, rating: .easy)
            try await store.answerNextCard(inDeck: spanish, rating: .easy)
            // The hour that has just begun: the next one is tomorrow.
            let hour = Calendar.current.component(.hour, from: .now)
            try await store.updateSchedulingPreferences { $0.rollover = UInt32(hour) }

            let model = DeckListModel(store: store)
            await model.refresh()

            let summary = model.summary
            #expect(summary.isCaughtUp)
            #expect(!summary.isHidden)
            #expect(summary.studied == 2)
            #expect(summary.minutes == nil)
            #expect(model.deckToStudy == nil)
            let timing = try await store.core.schedTimingToday()
            #expect(summary.next == .tomorrow(at: Date(timeIntervalSince1970: TimeInterval(timing.nextDayAt))))
        }
    }

    @Test("When a learning card comes back later today, the strip says when, less the learn-ahead limit")
    func caughtUpUntilALearningCard() async throws {
        try await withTemporaryCollection { store in
            // Without learning ahead, a card due in 10 minutes is not counted yet.
            try await store.updateSchedulingPreferences { $0.learnAheadSecs = 0 }
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 1, toDeck: spanish)
            // Good on a new card: the next learning step, 10 minutes away.
            try await store.answerNextCard(inDeck: spanish, rating: .good)

            let model = DeckListModel(store: store)
            await model.refresh()

            let summary = model.summary
            #expect(summary.isCaughtUp)
            guard case .learning(let seconds) = summary.next else {
                Issue.record("Expected a learning card later today, got \(String(describing: summary.next))")
                return
            }
            // 10 minutes, plus the up to 25% Anki adds to learning steps so
            // cards answered together do not come back together.
            #expect((540...780).contains(seconds), "\(seconds) s")
        }
    }

    @Test("Between midnight and the rollover hour, the next study day starts today, not tomorrow")
    func nextDayIsTodayAfterMidnight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)))
        }
        let start = try at(15, 4)

        #expect(try TodaySummary.Next.nextDay(at: start, now: at(14, 23, 59), calendar: calendar) == .tomorrow(at: start))
        #expect(try TodaySummary.Next.nextDay(at: start, now: at(15, 0), calendar: calendar) == .today(at: start))
        #expect(try TodaySummary.Next.nextDay(at: start, now: at(15, 3, 59), calendar: calendar) == .today(at: start))
        // With the day starting at midnight it is always tomorrow.
        #expect(try TodaySummary.Next.nextDay(at: at(15, 0), now: at(14, 23), calendar: calendar) == .tomorrow(at: at(15, 0)))
    }

    @Test("The strip says which day the next cards come, in each language", arguments: [
        ("en", "Next cards today at ", "Next cards tomorrow at "),
        ("zh-Hans", "下一批卡片今天 ", "下一批卡片明天 "),
        ("ja", "次のカードは今日 ", "次のカードは明日 "),
    ])
    func nextDayCopy(language: String, today: String, tomorrow: String) throws {
        let url = try #require(Bundle.module.url(forResource: language, withExtension: "lproj"))
        let bundle = try #require(Bundle(url: url))
        let locale = Locale(identifier: language)
        #expect(TodayCopy.next(.today(at: .now), bundle: bundle, locale: locale).hasPrefix(today))
        #expect(TodayCopy.next(.tomorrow(at: .now), bundle: bundle, locale: locale).hasPrefix(tomorrow))
    }

    @Test("The Study action asks for a session over whichever deck comes first; a deck link asks for one deck")
    func presentations() {
        #expect(DeckPresentation.studyAll.deckID == nil)
        #expect(DeckPresentation.studyAll.action == .studyAll)
        #expect(DeckPresentation(deckID: 5, showsOptions: true).action == .options)
        #expect(DeckPresentation(deckID: 5, showsOptions: false).action == .study)
        #expect(!DeckPresentation(deckID: 5, action: .customStudy).showsOptions)
    }
}

@MainActor
@Suite("The current deck and the Study action", .timeLimit(.minutes(1)))
struct CurrentDeckTests {
    @Test("The Study action starts with the current deck while it has cards left, then with the first deck in the list")
    func studyActionStartsWithTheCurrentDeck() async throws {
        try await withTemporaryCollection { store in
            try await store.addDeck(named: "Empty")
            let geography = try await store.addDeck(named: "Geography")
            let japanese = try await store.addDeck(named: "Languages::Japanese")
            try await store.addBasicNotes(count: 2, toDeck: geography)
            try await store.addBasicNotes(count: 2, toDeck: japanese)
            try await store.answerNextCard(inDeck: japanese, rating: .easy)

            let model = DeckListModel(store: store)
            await model.refresh()
            #expect(model.currentDeck?.name == "Japanese")
            #expect(model.deckToStudy?.name == "Japanese")
            // The action's numbers stay those of the whole collection.
            #expect(model.summary.remaining == 3)

            try await store.answerNextCard(inDeck: japanese, rating: .easy)
            await model.refresh()
            #expect(model.currentDeck?.name == "Japanese")
            #expect(model.deckToStudy?.name == "Geography")
        }
    }

    @Test("When the collection is just the Default deck, the Study action studies it; with nothing left, nothing")
    func studyActionWithOneDeck() async throws {
        try await withTemporaryCollection { store in
            let model = DeckListModel(store: store)
            await model.refresh()
            #expect(model.deckToStudy == nil)

            try await store.addBasicNotes(count: 2, toDeck: 1)
            await model.refresh()
            #expect(model.deckToStudy?.id == 1)
        }
    }

    @Test("After a session that went on to another deck, the mark is on the deck studied last")
    func markFollowsContinue() async throws {
        try await withTemporaryCollection { store in
            let geography = try await store.addDeck(named: "Geography")
            let history = try await store.addDeck(named: "History")
            try await store.addBasicNotes(count: 1, toDeck: geography)
            try await store.addBasicNotes(count: 2, toDeck: history)
            let model = DeckListModel(store: store)
            await model.refresh()

            // Opened from the list, finished, then Continue and Close.
            model.select(geography)
            #expect(model.currentDeck?.id == geography)
            let first = StudySessionModel(store: store, deckID: geography)
            await first.start()
            first.showAnswer()
            await first.answer(.easy)
            await StudySessionModel(store: store, deckID: history).start()
            model.sessionDidClose()
            await model.refresh()

            #expect(model.currentDeck?.id == history)
        }
    }

    @Test("Without a session the mark stays where it is when the core's current deck changes, as an import may do")
    func markStaysWithoutASession() async throws {
        try await withTemporaryCollection { store in
            let geography = try await store.addDeck(named: "Geography")
            let history = try await store.addDeck(named: "History")
            let model = DeckListModel(store: store)
            await model.refresh()
            model.select(geography)

            try await store.modify(.setCurrentDeck(.with { $0.did = history }))
            await model.refresh()
            #expect(model.currentDeck?.id == geography)

            // Once the marked deck is gone, the core's takes its place.
            try await store.modify(.removeDecks(.with { $0.dids = [geography] }))
            await model.refresh()
            #expect(model.currentDeck?.id == history)
        }
    }
}

@MainActor
@Suite("Decks left open", .timeLimit(.minutes(1)))
struct TimedRefreshTests {
    /// A deck whose only card is a learning card that comes back in `seconds`.
    private func addLearningCard(to store: CollectionStore, dueIn seconds: Int) async throws {
        try await store.updateSchedulingPreferences { $0.learnAheadSecs = 0 }
        let deck = try await store.addDeck(named: "Spanish")
        let id = try #require(try await store.addBasicNotes(count: 1, toDeck: deck).first)
        try await store.answerNextCard(inDeck: deck, rating: .good)
        var card = try await store.core.getCard(.with { $0.cid = id })
        card.due = Int32(Date.now.timeIntervalSince1970) + Int32(seconds)
        try await store.modify(.updateCards(.with { $0.cards = [card] }))
    }

    @Test("When a learning card comes back, the strip and the Study action count it without any other change")
    func refreshesWhenALearningCardIsDue() async throws {
        try await withTemporaryCollection { store in
            try await addLearningCard(to: store, dueIn: 3)
            let model = DeckListModel(store: store)
            let shown = Task { await model.run() }
            defer { shown.cancel() }
            try await eventually("the deck list loaded") { model.state == .loaded }
            #expect(model.summary.isCaughtUp)

            try await eventually(timeout: .seconds(10), "the learning card counted") {
                model.summary.counts == DeckCounts(new: 0, learning: 1, due: 0)
            }
            #expect(model.deckToStudy?.name == "Spanish")
        }
    }

    @Test("Once Decks is no longer followed, as when the Profile changes, the waiting refresh does not run")
    func cancelledWithTheDeckList() async throws {
        try await withTemporaryCollection { store in
            try await addLearningCard(to: store, dueIn: 3)
            let model = DeckListModel(store: store)
            let shown = Task { await model.run() }
            try await eventually("the deck list loaded") { model.state == .loaded }
            shown.cancel()
            await shown.value

            try await Task.sleep(for: .seconds(5))
            #expect(model.state == .loaded)
            #expect(model.summary.isCaughtUp)
        }
    }

    @Test("The next refresh is at the next learning time or the next study day, whichever is first")
    func nextRefreshTime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        func at(_ day: Int, _ hour: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour)))
        }
        let nextDay = try at(16, 4)
        func refresh(learningAt: Date? = nil, next: TodaySummary.Next? = nil) -> Date? {
            DeckListModel.nextRefresh(nextDayAt: nextDay, learningAt: learningAt, next: next, calendar: calendar)
        }

        #expect(refresh() == nextDay)
        #expect(try refresh(learningAt: at(15, 21)) == at(15, 21))
        #expect(try refresh(learningAt: at(16, 5)) == nextDay)
        // "Tomorrow at 4:00" becomes "today at 4:00" at midnight.
        #expect(try refresh(next: .tomorrow(at: nextDay)) == at(16, 0))
        #expect(refresh(next: .today(at: nextDay)) == nextDay)
        // A multi-minute learning wait refreshes at the next minute boundary.
        let now = try at(15, 20)
        #expect(
            try DeckListModel.nextRefresh(
                nextDayAt: nextDay,
                learningAt: now.addingTimeInterval(480),
                next: .learning(inSeconds: 480),
                now: now,
                calendar: calendar
            ) == now.addingTimeInterval(60)
        )
    }
}

private extension CollectionStore {
    /// Records a review as a sync brings it, at a time and of a kind the
    /// learner cannot choose.
    func addReview(at millisecond: Int64, ofCard cardID: Int64, kind: Int) async throws {
        let request: [String: Any] = [
            "kind": "query",
            "sql": """
                insert into revlog (id, cid, usn, ease, ivl, lastIvl, factor, time, type)
                values (?, ?, -1, 3, 1, 1, 2500, 1000, ?)
                """,
            "args": [millisecond, cardID, Int64(kind)],
            "first_row_only": false,
        ]
        let json = try JSONSerialization.data(withJSONObject: request)
        _ = try await core.runDbCommandProto(.with { $0.json = json })
    }
}
