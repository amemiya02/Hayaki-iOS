import CollectionTesting
import Foundation
@testable import StudyFeature
import Testing

/// The study bar's second line and what VoiceOver reads for it.
@Suite("Study bar")
struct StudyBarTests {
    private func bundle(_ language: String) throws -> Bundle {
        let url = try #require(Bundle.module.url(forResource: language, withExtension: "lproj"))
        return try #require(Bundle(url: url))
    }

    @Test("The counts carry their words, and VoiceOver hears the current queue and the minutes")
    func countsLabel() throws {
        let english = try bundle("en")
        let locale = Locale(identifier: "en_US")
        let status = StudyBarCounts(counts: StudyCounts(new: 8, learning: 1, due: 12), current: .due, minutes: 9)

        #expect(status.text(bundle: english, locale: locale) == "8 new · 1 learning · 12 due")
        #expect(status.accessibilityLabel(bundle: english, locale: locale)
            == "8 new, 1 learning, 12 due, current: due, about 9 minutes.")
        #expect(status.segments.map(\.isCurrent) == [false, false, true])
        #expect(StudyBarCounts.minutesText(9, bundle: english, locale: locale) == "9 min")

        let one = StudyBarCounts(counts: StudyCounts(new: 1, learning: 0, due: 0), current: .new, minutes: 1)
        #expect(one.accessibilityLabel(bundle: english, locale: locale)
            == "1 new, 0 learning, 0 due, current: new, about 1 minute.")
        let noCard = StudyBarCounts(counts: StudyCounts(new: 0, learning: 2, due: 0), current: nil, minutes: 2)
        #expect(noCard.accessibilityLabel(bundle: english, locale: locale)
            == "0 new, 2 learning, 0 due, about 2 minutes.")
    }

    @Test(
        "The words and the label are translated",
        arguments: [
            ("zh-Hans", "8 新卡片 · 1 学习中 · 12 待复习", "新卡片 8 张，学习中 1 张，待复习 12 张，当前：学习中，约 9 分钟。", "9 分钟"),
            ("ja", "8 新規 · 1 学習中 · 12 復習待ち", "新規8枚、学習中1枚、復習待ち12枚、現在：学習中、約9分。", "9分"),
        ]
    )
    func translatedCounts(language: String, text: String, label: String, minutes: String) throws {
        let bundle = try bundle(language)
        let locale = Locale(identifier: language)
        let status = StudyBarCounts(counts: StudyCounts(new: 8, learning: 1, due: 12), current: .learning, minutes: 9)
        #expect(status.text(bundle: bundle, locale: locale) == text)
        #expect(status.accessibilityLabel(bundle: bundle, locale: locale) == label)
        #expect(StudyBarCounts.minutesText(9, bundle: bundle, locale: locale) == minutes)
    }

    @Test(
        "From 60 minutes on the time is in hours and minutes, as in the deck list",
        arguments: [
            ("en", 59, "59 min", "about 59 minutes."), ("en", 60, "1 hr", "about 1 hour."),
            ("en", 157, "2 hr 37 min", "about 2 hours, 37 minutes."),
            ("zh-Hans", 59, "59 分钟", "约 59 分钟。"), ("zh-Hans", 157, "2小时37分钟", "约 2小时37分钟。"),
            ("ja", 59, "59分", "約59分。"), ("ja", 157, "2時間37分", "約2時間 37分。"),
        ]
    )
    func hours(language: String, minutes: Int, text: String, spoken: String) throws {
        let bundle = try bundle(language)
        let locale = Locale(identifier: language)
        #expect(StudyBarCounts.minutesText(minutes, bundle: bundle, locale: locale) == text)
        for current in [StudyBarCounts.Queue.due, nil] {
            let status = StudyBarCounts(counts: StudyCounts(new: 8, learning: 1, due: 12), current: current, minutes: minutes)
            #expect(status.accessibilityLabel(bundle: bundle, locale: locale).hasSuffix(spoken))
        }
    }

    @Test("Without review history each card takes 20 seconds and none fails")
    func estimateWithoutHistory() {
        let estimate = StudyEstimate()
        #expect(estimate.minutes(for: StudyCounts(new: 0, learning: 0, due: 0)) == 0)
        #expect(estimate.minutes(for: StudyCounts(new: 3, learning: 0, due: 0)) == 1)
        #expect(estimate.minutes(for: StudyCounts(new: 0, learning: 0, due: 30)) == 10)
        // Rounded down to nothing, but a card left still shows a minute.
        #expect(estimate.minutes(for: StudyCounts(new: 1, learning: 0, due: 0)) == 0)
        #expect(estimate.remainingMinutes(for: StudyCounts(new: 1, learning: 0, due: 0)) == 1)
        #expect(estimate.remainingMinutes(for: StudyCounts(new: 0, learning: 0, due: 0)) == 0)
    }

    @Test("The estimate adds the relearning steps the expected failures make, as on Android")
    func estimateWithHistory() {
        // New 30 s, review 10 s at 80%, relearning 6 s at 50%.
        let estimate = StudyEstimate(
            newRate: 0.9, newTime: 30_000, reviewRate: 0.8, reviewTime: 10_000,
            relearnRate: 0.5, relearnTime: 6_000
        )
        // 4 new (120 s) + 2 learning (12 s) + 20 due (200 s) = 332 s, then
        // failures: 4 + ceil(1) + ceil(4) = 9 to relearn; at 50%: 4, 2, 1
        // more steps = 7 × 6 s = 42 s. 374 s ≈ 6 minutes.
        #expect(estimate.minutes(for: StudyCounts(new: 4, learning: 2, due: 20)) == 6)

        let half = StudyEstimate(
            newRate: 0.5, newTime: 10_000, reviewRate: 0.5, reviewTime: 10_000,
            relearnRate: 0.5, relearnTime: 10_000
        )
        // 100 due at 10 s: 1,000 s. Half fail (50), then half of those
        // (25, 12, 6, 3, 1): 47 more relearning steps, 470 s. 24.5 min.
        #expect(half.minutes(for: StudyCounts(new: 0, learning: 0, due: 100)) == 25)
        // Every new card is assumed to need one relearning step.
        #expect(half.minutes(for: StudyCounts(new: 6, learning: 0, due: 0)) == 2)
    }

    @Test("Kinds of review without answers take Android's assumed figures")
    func missingFiguresAreAssumed() {
        let estimate = StudyEstimate(reviewRate: 0.8, reviewTime: 10_000)
        #expect(estimate.newRate == 1)
        #expect(estimate.newTime == 20_000)
        #expect(estimate.relearnRate == 1)
        #expect(estimate.relearnTime == 20_000)
        #expect(estimate.reviewRate == 0.8)
    }

    @MainActor
    @Test("Progress is the reviews made over those plus the cards left, through Again and Undo")
    func sessionProgress() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Progress")
            try await store.addBasicNotes(count: 4, toDeck: deck)
            let session = StudySessionModel(store: store, deckID: deck)
            await session.start()
            #expect(session.progress == 0)
            #expect(try #require(session.remainingMinutes) >= 1)

            session.showAnswer()
            await session.answer(.again)
            // Again keeps the card for today: 1 of 1 + 4.
            #expect(session.progress == 0.2)
            session.showAnswer()
            await session.answer(.easy)
            #expect(session.progress == 0.4)
            await session.undo()
            #expect(session.progress == 0.2)
        }
    }
}
