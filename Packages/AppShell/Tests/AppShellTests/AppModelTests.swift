import AppShell
import CollectionStore
import CollectionTesting
import Foundation
@testable import SyncFeature
import Testing

@MainActor
@Suite("Launching the app", .timeLimit(.minutes(1)))
struct AppModelTests {
    @Test("The first launch opens a new, empty collection with no setup; the next launch opens the same one")
    func firstAndLaterLaunch() async throws {
        let folder = try TemporaryFolder()
        let location = CollectionLocation(folder: folder.url.appendingPathComponent("Collection"))

        let firstLaunch = AppModel(location: { location }, language: "en")
        await firstLaunch.open()
        let first = try #require(firstLaunch.store)
        #expect(try await first.deckNames() == ["Default"])
        try await first.addDeck(named: "Spanish")
        // The app being terminated.
        try await first.close()

        let laterLaunch = AppModel(location: { location }, language: "en")
        await laterLaunch.open()
        let later = try #require(laterLaunch.store)
        #expect(try await later.deckNames() == ["Default", "Spanish"])
        try await later.close()
    }

    @Test("When the collection cannot be opened, the app says why instead of crashing")
    func openingFails() async throws {
        let folder = try TemporaryFolder()
        let notAFolder = folder.url.appendingPathComponent("file")
        try Data("not a collection".utf8).write(to: notAFolder)

        let launch = AppModel(location: { CollectionLocation(folder: notAFolder) }, language: "en")
        await launch.open()

        guard case .failed(let message) = launch.state else {
            Issue.record("Expected opening to fail, but the state is \(launch.state)")
            return
        }
        #expect(!message.isEmpty)
    }

    @Test("A download that replaces the collection is preceded by a backup in the profile's own folder")
    func downloadBacksUpTheProfile() async throws {
        let folder = try TemporaryFolder()
        let location = CollectionLocation(folder: folder.url.appendingPathComponent("Collection"))
        let backups = folder.url.appendingPathComponent("Backups")
        // Nothing listens there, so the download itself fails at once.
        let account = SyncAccount(server: URL(string: "http://127.0.0.1:1/"), userName: "alice", hostKey: "key")
        let app = AppModel(
            location: { location }, backupFolder: { backups }, language: "en",
            accountStorage: { _ in SignedInAccount(account: account) }
        )
        await app.open()
        let store = try #require(app.store)
        let sync = try #require(app.sync)
        try await store.addDeck(named: "Only Here")
        sync.status = .choosingDirection(.either)

        await sync.download()

        #expect(sync.status.failure?.reason == .unreachable)
        app.backups?.loadBackups()
        #expect(app.backups?.entries.count == 1)
        try await store.close()
    }

    @Test("A startup failure can recover with a collection package and retain the damaged database")
    func recoverAfterOpeningFails() async throws {
        let folder = try TemporaryFolder()
        let location = CollectionLocation(folder: folder.url.appendingPathComponent("Collection", isDirectory: true))
        let backups = folder.url.appendingPathComponent("Backups", isDirectory: true)
        try FileManager.default.createDirectory(at: location.folder, withIntermediateDirectories: true)
        let damaged = Data("not valid sqlite".utf8)
        try damaged.write(to: location.collectionFile)
        let model = AppModel(location: { location }, backupFolder: { backups }, language: "en")

        await model.open()

        #expect(model.canRecover)
        #expect(model.store == nil)

        await model.recoverCollection(from: FixturePackage.collection.url)

        let store = try #require(model.store)
        #expect(try await store.contents() == FixturePackage.collection.contents)
        let preserved = try FileManager.default.contentsOfDirectory(
            at: backups.appendingPathComponent("Recovery"), includingPropertiesForKeys: nil
        )
        let preservedFolder = try #require(preserved.first)
        #expect(try Data(contentsOf: preservedFolder.appendingPathComponent("collection.anki2")) == damaged)
        try await store.close()
    }

}

private struct SignedInAccount: SyncAccountStorage {
    let account: SyncAccount

    func load() throws -> SyncAccount? { account }
    func save(_ account: SyncAccount) throws {}
    func remove() throws {}
}
