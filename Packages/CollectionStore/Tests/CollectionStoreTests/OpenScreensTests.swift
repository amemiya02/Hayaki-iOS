@testable import CollectionStore
import CollectionTesting
import Testing

@MainActor
@Test("An editor counts as open until it closes, or until its window is gone without a word")
func openEditors() async throws {
    try await withTemporaryCollection { store in
        let closed = OpenScreen()
        var abandoned: OpenScreen? = OpenScreen()
        closed.open(in: store.openEditors)
        abandoned?.open(in: store.openEditors)

        closed.close()
        #expect(store.isEditing)

        abandoned = nil
        try await eventually("no editor left") { !store.isEditing }
    }
}

@MainActor
@Test("The app is studying until the last window's session closes")
func openStudySessions() async throws {
    try await withTemporaryCollection { store in
        let first = OpenScreen(), second = OpenScreen()
        first.open(in: store.openStudySessions)
        second.open(in: store.openStudySessions)
        // A session that comes back on screen is still the same one.
        first.open(in: store.openStudySessions)

        first.close()
        #expect(store.isStudying)
        #expect(!store.isEditing)

        second.close()
        #expect(!store.isStudying)
    }
}
