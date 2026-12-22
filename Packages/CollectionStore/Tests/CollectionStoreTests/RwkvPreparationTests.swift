import AnkiCore
import AnkiProto
@testable import CollectionStore
import CollectionTesting
import Foundation
import Synchronization
import Testing

/// Reading the decks with RWKV scheduling on, with a stand-in for the core's
/// model and the download of its weights.
@MainActor
@Suite("RWKV preparation", .timeLimit(.minutes(1)))
struct RwkvPreparationTests {
    @Test("When the weights cannot be downloaded, the decks show their usual counts and the next read does not download again")
    func downloadFails() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 2, toDeck: deck)
            let downloads = Mutex(0)
            store.rwkvPreparation.status = { _ in .with { $0.enabled = true } }
            store.rwkvPreparation.download = { _ in
                downloads.withLock { $0 += 1 }
                throw URLError(.notConnectedToInternet)
            }

            let tree = try await store.dueDeckTree()
            #expect(tree.children.first { $0.deckID == deck }?.newCount == 2)
            _ = try await store.dueDeckTree()
            #expect(downloads.withLock { $0 } == 1)

            // Asking for it, as Settings does, tries at once.
            await #expect(throws: URLError.self) { try await store.prepareRwkv() }
            #expect(downloads.withLock { $0 } == 2)
        }
    }

    @Test("A model that failed is left to the core: the decks show their usual counts and nothing signals a change")
    func preparationFailed() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 2, toDeck: deck)
            let starts = Mutex(0)
            store.rwkvPreparation.status = { _ in .with { $0.enabled = true; $0.state = .failed } }
            store.rwkvPreparation.download = { _ in }
            store.rwkvPreparation.start = { _ in
                starts.withLock { $0 += 1 }
                return .with { $0.enabled = true; $0.state = .failed }
            }
            let revision = store.changeRevision

            for _ in 0..<3 {
                let tree = try await store.dueDeckTree()
                #expect(tree.children.first { $0.deckID == deck }?.newCount == 2)
            }

            #expect(starts.withLock { $0 } == 0)
            #expect(store.changeRevision == revision)
        }
    }

    @Test("While the model is being prepared, reading the decks waits for its counts")
    func waitsWhilePreparing() async throws {
        try await withTemporaryCollection { store in
            let isReady = Mutex(false)
            let isRead = Mutex(false)
            store.rwkvPreparation.status = { _ in
                .with {
                    $0.enabled = true
                    $0.state = isReady.withLock { $0 } ? .ready : .preparing
                }
            }
            let reading = Task {
                let tree = try await store.dueDeckTree()
                isRead.withLock { $0 = true }
                return tree
            }

            try await Task.sleep(for: .milliseconds(300))
            #expect(!isRead.withLock { $0 })

            isReady.withLock { $0 = true }
            #expect(try await reading.value.children.map(\.name) == ["Default"])
        }
    }
}
