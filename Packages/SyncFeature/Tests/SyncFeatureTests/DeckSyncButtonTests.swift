import CollectionTesting
import Foundation
import SyncFeature
import Testing

/// The Decks toolbar shows the sync button, and its status dot, only once
/// sync is set up.
@MainActor
@Suite("Decks sync button", .timeLimit(.minutes(1)))
struct DeckSyncButtonTests {
    @Test("Without a sync account there is no sync button and no status dot")
    func hiddenWithoutAnAccount() async throws {
        try await withTemporaryCollection { store in
            let model = SyncModel(store: store, storage: MemoryAccountStorage(), network: { .unmetered })

            #expect(!model.hasAccount)
            #expect(model.badge == nil)

            // Typing a self-hosted address is not signing in.
            model.selectDestination(.selfHosted)
            model.serverAddress = "https://sync.example.org/"
            #expect(!model.hasAccount)
            #expect(model.badge == nil)
        }
    }

    @Test(
        "An AnkiWeb or self-hosted sign-in shows the button, and signing out hides it",
        arguments: [nil, URL(string: "https://sync.example.org/")]
    )
    func shownWithAnAccount(server: URL?) async throws {
        try await withTemporaryCollection { store in
            let account = SyncAccount(server: server, userName: "alice", hostKey: "key")
            let model = SyncModel(store: store, storage: MemoryAccountStorage(account), network: { .unmetered })
            #expect(model.hasAccount)

            model.signOut()
            #expect(!model.hasAccount)
            #expect(model.badge == nil)
        }
    }
}
