import CollectionStore
import CollectionTesting
import Foundation
import PDFKit
@testable import StatisticsFeature
import SwiftUI
import Testing

@MainActor
@Suite("Statistics PDF")
struct StatisticsPDFTests {
    @Test("The native report contains sections for the selected deck and period")
    func exportsSelectedDeckReport() async throws {
        try await withTemporaryCollection { store in
            let selected = try await store.addDeck(named: "Report Deck")
            let other = try await store.addDeck(named: "Other Deck")
            let cards = try await store.addBasicNotes(count: 2, toDeck: selected)
            try await store.makeReviewCardsDueToday(cards, intervalDays: 40)
            try await store.review(cards[0], rating: .good, daysAgo: 42, seconds: 11)
            try await store.addBasicNotes(count: 3, toDeck: other)

            let model = StatisticsModel(store: store)
            model.scope = .deck(id: selected)
            model.period = .allTime
            await model.refresh()
            let graphs = try #require(model.graphs)

            let report = try StatisticsPDF.make(
                graphs: graphs, preferences: model.preferences, scope: Text("Report Deck"),
                locale: Locale(identifier: "en")
            )
            let document = try #require(PDFDocument(data: report.data))
            #expect(document.pageCount >= 10)

            let text = (0..<document.pageCount).compactMap { document.page(at: $0)?.string }.joined()
            #expect(text.contains("Report Deck"))
            #expect(!text.contains("Other Deck"))
            #expect(text.contains("Card Counts"))
            #expect(text.contains("True Retention"))
            #expect(text.contains("Review Time"))
            let timePage = (0..<document.pageCount).compactMap { document.page(at: $0)?.string }
                .first { $0.contains("Average Answer Time") }
            #expect(timePage?.contains("11.0") == true)
        }
    }

    /// The words of the report on `period`, one string per page, with every run of white space as one space.
    private func pages(_ store: CollectionStore, period: StatisticsPeriod) async throws -> [String] {
        let model = StatisticsModel(store: store)
        model.period = period
        await model.refresh()
        let report = try StatisticsPDF.make(
            graphs: #require(model.graphs), preferences: model.preferences, scope: Text("All Decks"),
            locale: Locale(identifier: "en")
        )
        let document = try #require(PDFDocument(data: report.data))
        return (0..<document.pageCount).compactMap { document.page(at: $0)?.string }
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    }

    @Test("Future Due names the overdue cards apart from the coming days, and both add up to Total")
    func overdueIsApart() async throws {
        try await withTemporaryCollection { store in
            let cards = try await store.addBasicNotes(count: 7, toDeck: store.addDeck(named: "Spanish"))
            try await store.makeOverdue(byDays: 300, Array(cards[0..<4]))
            try await store.makeDue(inDays: 1, Array(cards[4..<7]))

            let page = try #require(await pages(store, period: .month).first { $0.contains("Future Due") })
            #expect(page.contains("3 cards due over the next 31 days · 4 overdue"))
            #expect(page.contains("Total 7"))
            // The axis starts at today, not on a day of last year.
            #expect(page.contains("Today"))
            #expect(!page.contains("-3"))
        }
    }

    @Test("A chart names the ends of its days, only the kinds of review it has, and no fraction of a percent")
    func chartText() async throws {
        try await withTemporaryCollection { store in
            let cards = try await store.addBasicNotes(count: 3, toDeck: store.addDeck(named: "Spanish"))
            try await store.makeReviewCardsDueToday(cards, intervalDays: 40)
            for (index, card) in cards.enumerated() {
                try await store.review(card, rating: .good, daysAgo: 3 + index)
            }
            let pages = try await pages(store, period: .month)
            let reviews = try #require(pages.first { $0.contains("Average over Period") })
            #expect(reviews.contains("30 days ago"))
            #expect(reviews.contains("Mature"))
            #expect(!reviews.contains("Filtered") && !reviews.contains("Relearning"))
            // Every card has the same ease, so there is nothing to chart.
            let ease = try #require(pages.first { $0.contains("Card Ease") })
            #expect(ease.contains("All 3 cards have an ease of 250%"))
            #expect(!ease.contains("249.6") && !ease.contains("250.4"))
        }
    }

    @Test("Hourly Breakdown names both of its plots and its hours")
    func hours() async throws {
        try await withTemporaryCollection { store in
            let cards = try await store.addBasicNotes(count: 1, toDeck: store.addDeck(named: "Spanish"))
            try await store.makeReviewCardsDueToday(cards, intervalDays: 40)
            try await store.review(cards[0], rating: .good, daysAgo: 1)
            let page = try #require(await pages(store, period: .month).first { $0.contains("Hourly Breakdown") })
            #expect(page.contains("Correct") && page.contains("Reviews"))
            #expect(page.replacing("\u{202F}", with: " ").contains("6 PM"))
        }
    }

    @Test("The calendar says what its shades mean")
    func shades() async throws {
        try await withTemporaryCollection { store in
            let cards = try await store.addBasicNotes(count: 1, toDeck: store.addDeck(named: "Spanish"))
            try await store.makeReviewCardsDueToday(cards, intervalDays: 40)
            try await store.review(cards[0], rating: .good, daysAgo: 0)
            let page = try #require(await pages(store, period: .month).first { $0.contains("Calendar") })
            #expect(page.contains("Less") && page.contains("More"))
        }
    }

    @Test("True Retention keeps the count behind every percentage in the report")
    func retentionCounts() async throws {
        try await withTemporaryCollection { store in
            let cards = try await store.addBasicNotes(count: 4, toDeck: store.addDeck(named: "Spanish"))
            try await store.makeReviewCardsDueToday(Array(cards[0..<3]), intervalDays: 5)
            try await store.makeReviewCardsDueToday([cards[3]], intervalDays: 40)
            try await store.review(cards[0], rating: .again, daysAgo: 2)
            for card in cards[1...] { try await store.review(card, rating: .good, daysAgo: 2) }

            let page = try #require(await pages(store, period: .month).first { $0.contains("True Retention") })
            #expect(page.contains("Young 2 of 3 (66.7%)"))
            #expect(page.contains("Mature 1 of 1 (100.0%)"))
            #expect(page.contains("All Cards 3 of 4 (75.0%)"))
        }
    }
}
