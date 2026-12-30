import CollectionStore
import CollectionTesting
@testable import DeckOptionsFeature
import SwiftUI
import Testing

/// What the rows of deck options say without being opened.
@MainActor
@Suite("Deck options: what the rows say", .timeLimit(.minutes(1)))
struct OptionDisplayTests {
    @Test("The limits of this deck and of today are named with their numbers")
    func ownLimits() async throws {
        try await withTemporaryCollection { store in
            let model = await openOptions(store, deck: try await store.addDeck(named: "Spanish"))
            #expect(model.deckLimits == nil && model.todayLimits == nil)

            model.deckNewCardsLimit = 10
            #expect(model.deckLimits == "10 new")
            model.deckReviewsLimit = 200
            #expect(model.deckLimits == "10 new · 200 reviews")

            model.todayReviewsLimit = 50
            #expect(model.todayLimits == "50 reviews")
            model.todayReviewsLimit = nil
            #expect(model.todayLimits == nil)
        }
    }

    @Test("Easy Days are one row of seven columns where the words fit, else a row for each day")
    func easyDaysFit() async throws {
        func rows(width: CGFloat) -> HostedScreen {
            HostedScreen(VStack { EasyDaysRows(values: .constant([])) }, width: width)
        }
        let wide = rows(width: 700), narrow = rows(width: 250)
        defer { wide.close(); narrow.close() }
        try await eventually("a row for each day") { narrow.contentHeight > 130 }
        #expect(wide.contentHeight < 100)
    }
}
