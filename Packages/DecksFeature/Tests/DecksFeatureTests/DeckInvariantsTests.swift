import AnkiCore
import CollectionStore
import CollectionTesting
@testable import DecksFeature
import Testing

@MainActor
@Suite("DeckListModel invariants & counterexamples", .timeLimit(.minutes(1)))
struct DeckInvariantsTests {
    @Test("Counterexample: blank parent or middle deck path components are rejected")
    func rejectsBlankParentSegments() async throws {
        try await withTemporaryCollection { store in
            let model = DeckListModel(store: store)
            await model.refresh()
            let badNames = ["", "   ", " ::Child", "Parent:: ", "Parent:: ::Child", "::Lead", "Trail::"]
            for name in badNames {
                await #expect(throws: CoreError.self) {
                    try await model.createDeck(named: name, inside: nil)
                }
            }
            let validID = try await model.createDeck(named: "Languages::Japanese", inside: nil)
            #expect(model.deck(validID)?.fullName == "Languages::Japanese")
        }
    }
}
