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

    @Test("After the cause of a failed start is gone, trying again opens the collection")
    func retryAfterOpeningFails() async throws {
        let folder = try TemporaryFolder()
        let place = folder.url.appendingPathComponent("Collection")
        try Data("in the way".utf8).write(to: place)
        let app = AppModel(location: { CollectionLocation(folder: place) }, language: "en")
        await app.open()
        #expect(app.store == nil)

        await app.retryOpening()
        guard case .failed = app.state else {
            Issue.record("Expected opening to fail again, but the state is \(app.state)")
            return
        }

        try FileManager.default.removeItem(at: place)
        await app.retryOpening()
        let store = try #require(app.store)
        #expect(try await store.deckNames() == ["Default"])
        try await store.close()
    }

    @Test("When a profile's collection is damaged, its own backups are offered, newest first, and one of them restores it")
    func recoverFromABackup() async throws {
        try await withDamagedProfile { app, profiles in
            #expect(app.recoveryBackups.map(\.name) == profiles.backups)

            let newest = try #require(app.recoveryBackups.first)
            await app.recoverCollection(from: newest.url)

            let store = try #require(app.store)
            #expect(app.activeProfile == profiles.damaged)
            #expect(try await store.deckNames() == ["Default", "French", "Verbs"])
        }
    }

    @Test("When a profile's collection is damaged, another profile can be opened, now and at the next launch")
    func openAnotherProfileInstead() async throws {
        try await withDamagedProfile { app, profiles in
            await app.openProfile(profiles.original.id)

            let store = try #require(app.store)
            #expect(app.activeProfile == profiles.original)
            #expect(try await store.deckNames() == ["Default", "Spanish"])
            try await store.close()

            let restarted = profiles.launch()
            await restarted.open()
            let reopened = try #require(restarted.store)
            #expect(restarted.activeProfile == profiles.original)
            #expect(restarted.profiles.contains(profiles.damaged))
            try await reopened.close()
        }
    }

    @Test("When the other profile cannot open either, its own backups are offered, not those of the first")
    func bothProfilesAreDamaged() async throws {
        try await withDamagedProfile { app, profiles in
            try damage(profiles.originalLocation)

            await app.openProfile(profiles.original.id)
            #expect(app.store == nil)
            #expect(app.activeProfile == profiles.original)
            #expect(app.canRecover)
            #expect(app.recoveryBackups.isEmpty)

            await app.openProfile(profiles.damaged.id)
            #expect(app.activeProfile == profiles.damaged)
            #expect(app.recoveryBackups.map(\.name) == profiles.backups)
        }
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

    @MainActor
    private struct TwoProfiles {
        let original: CollectionProfile
        let originalLocation: CollectionLocation
        let damaged: CollectionProfile
        /// The names of the damaged profile's backups, newest first.
        let backups: [String]
        let launch: () -> AppModel
    }

    /// Runs `body` with an app that has two profiles and could not open the second, its active one.
    private func withDamagedProfile(_ body: (AppModel, TwoProfiles) async throws -> Void) async throws {
        let folder = try TemporaryFolder()
        let location = CollectionLocation(folder: folder.url.appendingPathComponent("Collection"))
        let backupFolder = folder.url.appendingPathComponent("Backups")
        let suite = "HayakiAppModelTests.\(UUID())"
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        func launch() -> AppModel {
            AppModel(location: { location }, backupFolder: { backupFolder }, language: "en", preferences: preferences)
        }

        let healthy = launch()
        await healthy.open()
        let original = healthy.activeProfile
        try await healthy.store?.addDeck(named: "Spanish")
        let second = try healthy.addProfile(named: "Second")
        try await healthy.switchProfile(to: second.id)
        let store = try #require(healthy.store)
        let backups = try #require(healthy.backups)
        try await store.addDeck(named: "French")
        await backups.createBackup()
        // The core names a backup after the second it is made in.
        try await Task.sleep(for: .milliseconds(1100))
        try await store.addDeck(named: "Verbs")
        await backups.createBackup()
        #expect(backups.entries.count == 2)
        try await store.close()
        try damage(store.location)

        let app = launch()
        await app.open()
        #expect(app.store == nil)
        #expect(app.activeProfile == second)
        try await body(app, TwoProfiles(
            original: original, originalLocation: location, damaged: second, backups: backups.entries.map(\.name), launch: launch
        ))
        try? await app.store?.close()
    }

    private func damage(_ location: CollectionLocation) throws {
        for suffix in ["-wal", "-shm"] {
            try? FileManager.default.removeItem(atPath: location.collectionFile.path + suffix)
        }
        try Data("not valid sqlite".utf8).write(to: location.collectionFile)
    }
}

private struct SignedInAccount: SyncAccountStorage {
    let account: SyncAccount

    func load() throws -> SyncAccount? { account }
    func save(_ account: SyncAccount) throws {}
    func remove() throws {}
}
