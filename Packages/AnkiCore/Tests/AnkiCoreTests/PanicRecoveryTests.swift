@testable import AnkiCore
import AnkiProto
import Foundation
import Testing

/// What the client does after a panic inside the core. No call is known to panic while a collection is open
/// without going to the network first, so these tests start the recovery themselves.
@Suite("Recovery from a panic", .timeLimit(.minutes(1)))
struct PanicRecoveryTests {
    @Test("The collection that was open is open again for the next call")
    func collectionIsReopened() async throws {
        let collection = try TemporaryCollection()
        let core = try await CoreClient(language: "en")
        try await core.openCollection(collection.openRequest)
        try await core.addDeck(named: "Spanish")
        let decks = try await core.deckNames()

        core.replaceBackend()

        #expect(try await core.deckNames() == decks)
        // It is open as before: changes are kept, and it can be closed and opened.
        try await core.addDeck(named: "Verbs")
        try await core.closeCollection(.init())
        try await core.openCollection(collection.openRequest)
        #expect(try await core.deckNames() == ["Default", "Spanish", "Verbs"])
        try await core.closeCollection(.init())
    }

    @Test("The collection is opened again even while another thread is still in a call to the old backend")
    func reopeningWaitsForTheOldBackend() async throws {
        let collection = try TemporaryCollection()
        let core = try await CoreClient(language: "en")
        try await core.openCollection(collection.openRequest)
        try await core.addBasicNotes(count: 10_000)
        let backups = collection.folder.appendingPathComponent("Backups")
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        let backup = Task {
            try await core.createBackupInBackground(.with { $0.backupFolder = backups.path })
        }
        while try FileManager.default.contentsOfDirectory(atPath: backups.path).isEmpty {
            try await Task.sleep(for: .milliseconds(1))
        }

        core.replaceBackend()

        #expect(try await core.deckNames() == ["Default"])
        #expect(try await backup.value)
        try await core.closeCollection(.init())
    }

    @Test("A collection that was closed stays closed")
    func closedCollectionStaysClosed() async throws {
        let collection = try TemporaryCollection()
        let core = try await CoreClient(language: "en")
        try await core.openCollection(collection.openRequest)
        try await core.closeCollection(.init())

        core.replaceBackend()

        let error = await #expect(throws: CoreError.self) { try await core.deckNames() }
        #expect(error?.kind == .invalidInput)
        try await core.openCollection(collection.openRequest)
        #expect(try await core.deckNames() == ["Default"])
        try await core.closeCollection(.init())
    }

    @Test("While the collection cannot be opened, calls say why, and it opens as soon as it can")
    func reopeningFailsForAWhile() async throws {
        let collection = try TemporaryCollection()
        let core = try await CoreClient(language: "en")
        try await core.openCollection(collection.openRequest)
        try await core.addDeck(named: "Spanish")
        core.replaceBackend()
        // Another process has the file.
        let other = try await CoreClient(language: "en")
        try await other.openCollection(collection.openRequest)

        let error = await #expect(throws: CoreError.self) { try await core.deckNames() }
        #expect(error?.kind == .dbError)

        try await other.closeCollection(.init())
        #expect(try await core.deckNames() == ["Default", "Spanish"])
        try await core.closeCollection(.init())
    }
}

private extension CoreClient {
    func addDeck(named name: String) async throws {
        var deck = try await newDeck()
        deck.name = name
        _ = try await addDeck(deck)
    }

    func deckNames() async throws -> [String] {
        try await getDeckNames(.with { $0.skipEmptyDefault = false; $0.includeFiltered = true }).entries.map(\.name)
    }
}
