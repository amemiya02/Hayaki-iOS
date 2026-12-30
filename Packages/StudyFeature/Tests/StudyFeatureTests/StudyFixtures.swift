import AnkiCore
import AnkiProto
import CollectionStore
import CollectionTesting
import Foundation
import StudyFeature

extension CollectionStore {
    /// Moves the cards matching `search` into a deck of their own, due today,
    /// and starts a study session over that deck, so a test can study
    /// particular fixture cards whatever the fixture's scheduling.
    @MainActor
    func studySession(ofCardsMatching search: String) async throws -> StudySessionModel {
        let cardIDs = try await cardIDs(matching: search)
        let deck = try await addDeck(named: "Under test \(cardIDs.first ?? 0)")
        try await modify(.setDeck(.with {
            $0.cardIds = cardIDs
            $0.deckID = deck
        }))
        try await makeDueToday(cardIDs)
        let session = StudySessionModel(store: self, deckID: deck)
        await session.start()
        return session
    }

    /// Changes the collection file directly, for what only time does.
    func execute(_ sql: String) async throws {
        let request: [String: Any] = ["kind": "query", "sql": sql, "args": [Any](), "first_row_only": false]
        let json = try JSONSerialization.data(withJSONObject: request)
        _ = try await core.runDbCommandProto(.with { $0.json = json })
    }
}

extension StudySessionModel {
    /// Reports the shown side as drawn, as the card's web view does once the
    /// side is visible.
    @MainActor
    func drawShownSide() {
        if let side = shownSide { sideDidRender(side) }
    }
}
