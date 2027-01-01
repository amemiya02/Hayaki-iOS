import AnkiCore
import AnkiProto
import CollectionStore
import CollectionTesting
import Foundation
import Observation
@testable import StudyFeature
import Synchronization
import Testing

@MainActor
@Suite("Studying a deck", .timeLimit(.minutes(1)))
struct StudySessionTests {
    @Test("Starting a deck shows the question side of its first card, with today's counts")
    func startShowsFirstQuestion() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 2, toDeck: spanish)

            let session = StudySessionModel(store: store, deckID: spanish)
            await session.start()

            let card = try #require(session.state.question)
            #expect(card.question.html.contains("Question 0"))
            #expect(!card.question.html.contains("Answer 0"))
            #expect(session.counts == StudyCounts(new: 2, learning: 0, due: 0))
        }
    }

    @Test("The first card does not wait for the averages behind the minutes left, and no wrong minutes are shown meanwhile")
    func firstCardComesBeforeTheEstimate() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 3, toDeck: spanish)
            let session = StudySessionModel(store: store, deckID: spanish)

            let bundle = try #require(Bundle.module.url(forResource: "en", withExtension: "lproj").flatMap(Bundle.init(url:)))
            let english = Locale(identifier: "en_US")

            // The minutes at the moment the first card is shown, and what
            // VoiceOver reads then.
            let minutesWithFirstCard = Mutex<Int?>(-1)
            let spokenWithFirstCard = Mutex("")
            withObservationTracking { _ = session.state } onChange: {
                MainActor.assumeIsolated {
                    let minutes: Int? = session.remainingMinutes
                    minutesWithFirstCard.withLock { $0 = minutes }
                    let spoken = session.barCounts.accessibilityLabel(bundle: bundle, locale: english)
                    spokenWithFirstCard.withLock { $0 = spoken }
                }
            }
            await session.start()

            #expect(session.state.question != nil)
            #expect(minutesWithFirstCard.withLock { $0 } == nil)
            #expect(spokenWithFirstCard.withLock { $0 } == "3 new, 0 learning, 0 due, current: new.")
            // 3 × 20 s, without history.
            #expect(session.remainingMinutes == 1)
            #expect(session.barCounts.accessibilityLabel(bundle: bundle, locale: english)
                == "3 new, 0 learning, 0 due, current: new, about 1 minute.")
        }
    }

    @Test("Revealing shows the answer side, which for Basic repeats the question above the answer")
    func revealShowsAnswer() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 1, toDeck: spanish)
            let session = StudySessionModel(store: store, deckID: spanish)
            await session.start()

            session.showAnswer()

            let card = try #require(session.state.answer)
            #expect(session.state.question == nil)
            let answer = card.answer.html
            let question = try #require(answer.range(of: "Question 0"))
            let separator = try #require(answer.range(of: "<hr id=answer>"))
            let back = try #require(answer.range(of: "Answer 0"))
            #expect(question.upperBound <= separator.lowerBound && separator.upperBound <= back.lowerBound)
        }
    }

    @Test("Show Answer waits until the question has drawn, so a card is never revealed unseen")
    func showAnswerWaitsForTheQuestion() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 2, toDeck: spanish)
            let session = StudySessionModel(store: store, deckID: spanish)
            await session.start()
            let first = try #require(session.state.question)

            // The web view has not drawn the question yet.
            #expect(!session.canShowAnswer)
            #expect(await session.perform(.showAnswer) == false)
            #expect(session.state.question?.id == first.id)

            // A report about another showing of the card changes nothing.
            let shown = try #require(session.shownSide)
            session.sideDidRender(ShownSide(cardID: first.id, isAnswer: false, presentation: shown.presentation - 1))
            #expect(!session.canShowAnswer)

            session.sideDidRender(shown)
            #expect(session.canShowAnswer)
            #expect(await session.perform(.showAnswer))
            #expect(session.state.answer?.id == first.id)

            // The next card's question has to draw before it can be revealed.
            await session.answer(.easy)
            #expect(session.state.question != nil)
            #expect(!session.canShowAnswer)
            #expect(await session.perform(.showAnswer) == false)
            session.drawShownSide()
            #expect(session.canShowAnswer)
        }
    }

    @Test("A rating is kept for the Undo chip with its interval, spelt out for VoiceOver, until it is undone")
    func lastAnswerForTheUndoChip() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 2, toDeck: spanish)
            let session = StudySessionModel(store: store, deckID: spanish)
            await session.start()
            let card = try #require(session.state.question)
            #expect(session.lastAnswer == nil)

            session.showAnswer()
            await session.answer(.good)

            let answer = try #require(session.lastAnswer)
            #expect(answer.rating == .good)
            #expect(answer.number == 1)
            #expect(answer.interval == card.intervals[.good])
            // A new card's Good is its second learning step, ten minutes,
            // which the button marks as within the learn-ahead limit.
            #expect(answer.interval == "<10m")
            #expect(answer.spokenInterval == "10 minutes")

            await session.undo()
            #expect(session.lastAnswer == nil)
            #expect(session.state.question?.id == card.id)
        }
    }

    @Test("The next card does not wait for the interval spelt out for VoiceOver")
    func nextCardComesBeforeTheSpokenInterval() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 2, toDeck: spanish)
            let session = StudySessionModel(store: store, deckID: spanish)
            await session.start()
            session.showAnswer()

            // The spoken interval at the moment the next card is shown.
            let spokenWithNextCard = Mutex<String?>(nil)
            withObservationTracking { _ = session.state } onChange: {
                MainActor.assumeIsolated {
                    let spoken = session.lastAnswer?.spokenInterval
                    spokenWithNextCard.withLock { $0 = spoken }
                }
            }
            await session.answer(.good)

            #expect(spokenWithNextCard.withLock { $0 } == "")
            #expect(session.lastAnswer?.spokenInterval == "10 minutes")
        }
    }

    @Test("Once another undoable step follows a rating, the Undo chip no longer offers to undo that rating")
    func lastAnswerEndsWithTheNextUndoableStep() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 2, toDeck: spanish)
            let session = StudySessionModel(store: store, deckID: spanish)
            await session.start()

            session.showAnswer()
            await session.answer(.easy)
            #expect(session.lastAnswer?.rating == .easy)

            // Undo would now remove the flag, not the rating.
            #expect(await session.perform(.flagRed))
            #expect(session.lastAnswer == nil)
        }
    }

    @Test("Each rating shows the interval the core says it would give")
    func intervalsOnRatings() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let cardID = try #require(try await store.addBasicNotes(count: 1, toDeck: spanish).first)
            let session = StudySessionModel(store: store, deckID: spanish)
            await session.start()

            let card = try #require(session.state.question)
            let states = try await store.core.getSchedulingStates(.with { $0.cid = cardID })
            let described = try await store.core.describeNextStates(states).vals
                .map { $0.filter { !"\u{2068}\u{2069}".contains($0) } }
            #expect(Rating.allCases.map { card.intervals[$0] } == described)
            // A new card answered Easy leaves learning at once, so Easy's
            // interval is a different, longer one than Again's.
            #expect(card.intervals[.easy] != card.intervals[.again])
            #expect(Rating.allCases.allSatisfy { !card.intervals[$0].isEmpty })
        }
    }

    @Test("Rating a card records the review, moves on to the next card and the counts drop")
    func ratingMovesOn() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 2, toDeck: spanish)
            let session = StudySessionModel(store: store, deckID: spanish)
            await session.start()
            let first = try #require(session.state.question)

            session.showAnswer()
            await session.answer(.easy)

            let second = try #require(session.state.question)
            #expect(second.id != first.id)
            #expect(session.counts == StudyCounts(new: 1, learning: 0, due: 0))
            #expect(session.reviewedCount == 1)
            #expect(try await store.reviewCount(matching: "cid:\(first.id)") == 1)
        }
    }

    @Test(
        "Again, Hard and Good keep a new card in learning, so it comes back today; Easy sends it away",
        arguments: Rating.allCases
    )
    func eachRating(rating: Rating) async throws {
        try await withTemporaryCollection { store in
            // Keep the next day rollover hours away, so a learning step a few
            // minutes ahead always falls on the same scheduler day.
            let rollover = Calendar.current.component(.hour, from: Date.now.addingTimeInterval(12 * 3600))
            try await store.updateSchedulingPreferences { $0.rollover = UInt32(rollover) }
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 1, toDeck: spanish)
            let session = StudySessionModel(store: store, deckID: spanish)
            await session.start()
            let card = try #require(session.state.question)

            session.showAnswer()
            await session.answer(rating)

            let logs = try await store.core.getReviewLogs(.with { $0.cid = card.id }).entries
            #expect(logs.map(\.buttonChosen) == [UInt32(Rating.allCases.firstIndex(of: rating)! + 1)])
            if rating == .easy {
                #expect(session.state.finished != nil)
                #expect(session.counts == StudyCounts(new: 0, learning: 0, due: 0))
            } else {
                // Learning steps are minutes away, within Anki's learn-ahead
                // limit, so the same card is shown again straight away.
                #expect(session.state.question?.id == card.id)
                #expect(session.counts == StudyCounts(new: 0, learning: 1, due: 0))
            }
        }
    }

    @Test("Review cards due today are counted as due, and the count drops as they are answered")
    func dueReviewCards() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.makeDueToday(store.addBasicNotes(count: 2, toDeck: spanish))
            let session = StudySessionModel(store: store, deckID: spanish)
            await session.start()
            #expect(session.counts == StudyCounts(new: 0, learning: 0, due: 2))

            session.showAnswer()
            await session.answer(.good)

            #expect(session.counts == StudyCounts(new: 0, learning: 0, due: 1))
            #expect(session.state.question != nil)
        }
    }

    @Test("Studying a fixture collection's deck to the end finishes the session with a summary")
    func studyFixtureDeckToTheEnd() async throws {
        try await withTemporaryCollection { store in
            try await store.importFixture(.collection)
            let languages = try await store.deckID(named: "Languages")
            let session = StudySessionModel(store: store, deckID: languages)
            await session.start()
            var remaining = session.counts.new + session.counts.learning + session.counts.due
            #expect(remaining > 0)

            var reviews = 0
            while let card = session.state.question {
                #expect(!card.question.html.isEmpty)
                session.showAnswer()
                await session.answer(.easy)
                reviews += 1
                let left = session.counts.new + session.counts.learning + session.counts.due
                #expect(left < remaining, "each Easy answer takes a card out of today's study")
                remaining = left
                try #require(reviews <= 10, "the session should end")
            }

            let summary = try #require(session.state.finished)
            #expect(summary.reviewed == reviews)
            // The core's line covers the whole collection's studying today.
            #expect(summary.studiedToday.hasPrefix("Studied "))
            #expect(session.counts == StudyCounts(new: 0, learning: 0, due: 0))
            // A new session over the finished deck has nothing to show.
            let again = StudySessionModel(store: store, deckID: languages)
            await again.start()
            #expect(again.state.finished?.reviewed == 0)
        }
    }

    @Test("While the session runs, editing the shown card's note redraws the same card and side with the new content")
    func noteEditedMidSession() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 2, toDeck: spanish)
            let session = StudySessionModel(store: store, deckID: spanish)
            let shown = Task { await session.run() }
            defer { shown.cancel() }
            try await eventually("the first card shown") { session.state.question != nil }
            session.showAnswer()
            let card = try #require(session.state.answer)

            var note = try await store.core.getNote(.with { $0.nid = card.noteID })
            note.fields[1] = "Corrected answer"
            try await store.modify(.updateNotes(.with { $0.notes = [note] }))

            try await eventually("the corrected answer shown") {
                session.state.answer?.answer.html.contains("Corrected answer") == true
            }
            #expect(session.state.answer?.id == card.id)
            #expect(session.reviewedCount == 0)
        }
    }

    @Test("A rating given after the day has changed is not saved: the card stays, up to date, to be rated again")
    func ratingAfterTheDayChanged() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let cardID = try #require(try await store.addBasicNotes(count: 1, toDeck: spanish).first)
            try await store.makeReviewCardsDueToday([cardID], intervalDays: 10)
            let session = StudySessionModel(store: store, deckID: spanish)
            await session.start()
            session.showAnswer()
            let yesterday = try #require(session.state.answer)

            try await store.beginNextDay()
            await session.answer(.good)

            let today = try #require(session.state.answer, "\(session.state)")
            #expect(today.id == cardID)
            #expect(today.states != yesterday.states)
            #expect(session.ratingWasRefused)
            #expect(session.reviewedCount == 0)

            await session.answer(.good)
            #expect(!session.ratingWasRefused)
            #expect(session.reviewedCount == 1)
            #expect(session.state.finished?.reviewed == 1)
        }
    }

    @Test("After another window has begun another deck, a refused rating brings this session's own card back")
    func ratingAfterAnotherWindowStudied() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let french = try await store.addDeck(named: "French")
            let cardID = try #require(try await store.addBasicNotes(count: 1, toDeck: spanish).first)
            try await store.addBasicNotes(count: 1, toDeck: french)
            let session = StudySessionModel(store: store, deckID: spanish)
            await session.start()
            session.showAnswer()

            await StudySessionModel(store: store, deckID: french).start()
            await session.answer(.good)

            #expect(session.state.answer?.id == cardID, "\(session.state)")
            #expect(session.ratingWasRefused)

            await session.answer(.good)
            #expect(session.reviewedCount == 1)
        }
    }

    @Test("Coming back the next morning keeps the shown answer, up to date, and the rating is saved")
    func returningTheNextDay() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.makeReviewCardsDueToday(store.addBasicNotes(count: 2, toDeck: spanish), intervalDays: 10)
            let session = StudySessionModel(store: store, deckID: spanish)
            await session.start()
            session.showAnswer()
            await session.answer(.good)
            session.showAnswer()
            let shown = try #require(session.shownSide)

            // Later the same day, the queue is not read again.
            let wasRead = Mutex(false)
            withObservationTracking { _ = session.isPerformingAction } onChange: { wasRead.withLock { $0 = true } }
            await session.refreshIfDayChanged()
            #expect(wasRead.withLock { !$0 })

            try await store.beginNextDay()
            await session.refreshIfDayChanged()

            #expect(session.shownSide == shown)
            await session.answer(.good)
            #expect(session.reviewedCount == 2)
            #expect(session.state.finished != nil)
        }
    }

    @Test("A finished deck left open overnight goes on with the next day's cards")
    func finishedDeckTheNextDay() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.makeDue(inDays: 1, store.addBasicNotes(count: 1, toDeck: spanish))
            let session = StudySessionModel(store: store, deckID: spanish)
            await session.start()
            #expect(session.state.finished != nil)

            try await store.beginNextDay()
            await session.refreshIfDayChanged()

            #expect(session.state.question != nil)
            #expect(session.counts.due == 1)
        }
    }

    @Test("A deck with nothing left for today shows the finished state at once")
    func nothingToStudy() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.suspend(store.addBasicNotes(count: 1, toDeck: spanish))
            let session = StudySessionModel(store: store, deckID: spanish)
            await session.start()

            let summary = try #require(session.state.finished)
            #expect(summary.reviewed == 0)
            #expect(summary.learningLaterToday == 0)
        }
    }
}

private extension CollectionStore {
    /// Begins the next scheduler day, as the clock does at the rollover hour:
    /// the core counts days from the collection's creation.
    func beginNextDay() async throws {
        try await execute("update col set crt = crt - 86400")
        // It remembers the day until the rollover hour changes, here to
        // midnight, which has always passed.
        _ = try await core.updateSchedulingPreferences { $0.rollover = 0 }
    }
}
