import CollectionStore
import CollectionTesting
import Foundation
@testable import SyncFeature
import Testing

/// What happens to this device's collection before the server's replaces it. No server is needed: nothing
/// listens at the address, so a transfer that starts fails at once.
@MainActor
@Suite("Backup before downloading", .timeLimit(.minutes(1)))
struct DownloadBackupTests {
    @Test("Replacing this device's collection saves a backup of it first")
    func downloadMakesABackup() async throws {
        try await withTemporaryCollection { store in
            let folder = try TemporaryFolder()
            let backups = folder.url.appendingPathComponent("Backups")
            try await store.addBasicNotes(count: 3, toDeck: store.addDeck(named: "Only Here"))
            let expected = try await store.snapshot()
            let model = signedIn(store, backupFolder: backups)

            await model.download()

            #expect(model.status.failure?.reason == .unreachable)
            let package = try #require(try FileManager.default.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil).first)
            try await withTemporaryCollection { restored in
                try await restored.replace { core, location in
                    try await core.importCollectionPackage(.with {
                        $0.colPath = location.collectionFile.path
                        $0.backupPath = package.path
                        $0.mediaFolder = location.mediaFolder.path
                        $0.mediaDb = location.mediaDatabase.path
                    })
                }
                #expect(try await restored.snapshot() == expected)
            }
        }
    }

    @Test("When the backup fails, nothing is downloaded, and trying again does not skip the backup")
    func failedBackupStopsTheDownload() async throws {
        try await withTemporaryCollection { store in
            let folder = try TemporaryFolder()
            let backups = folder.url.appendingPathComponent("Backups")
            // The folder is there, but the core cannot write in it.
            try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o500])
            try await store.addBasicNotes(count: 1, toDeck: store.addDeck(named: "Only Here"))
            let expected = try await store.snapshot()
            let model = signedIn(store, backupFolder: backups)

            for _ in 0..<2 {
                await model.download()

                #expect(model.status.failure?.reason == .backup)
                #expect(model.status.failure?.detail?.isEmpty == false)
                #expect(try await store.snapshot() == expected)
                model.status = .choosingDirection(.either)
            }

            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: backups.path)
            await model.download()

            #expect(model.status.failure?.reason == .unreachable)
            #expect(try FileManager.default.contentsOfDirectory(atPath: backups.path).count == 1)
        }
    }

    @Test("A backup deleted in the Files app is made again before the download")
    func deletedBackupIsMadeAgain() async throws {
        try await withTemporaryCollection { store in
            let folder = try TemporaryFolder()
            let backups = folder.url
            try await store.addBasicNotes(count: 1, toDeck: store.addDeck(named: "Only Here"))
            #expect(try await store.backUp(to: backups, force: false))
            for file in try FileManager.default.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil) {
                try FileManager.default.removeItem(at: file)
            }
            let model = signedIn(store, backupFolder: backups)

            await model.download()

            #expect(model.status.failure?.reason == .unreachable)
            #expect(model.backedUpBeforeDownload)
            #expect(try FileManager.default.contentsOfDirectory(atPath: backups.path).count == 1)
        }
    }

    @Test("When an automatic backup under way fails, the download does not go ahead without one")
    func automaticBackupFailsMeanwhile() async throws {
        try await withTemporaryCollection { store in
            let folder = try TemporaryFolder()
            let backups = folder.url
            try await addSlowToBackUpNotes(to: store)
            let model = signedIn(store, backupFolder: backups)
            let automatic = Task { try await store.backUp(to: backups, force: false) }
            try await eventually("the backup being written") { !files(in: backups).isEmpty }
            // The core lists the folder once the file is written, and fails.
            try FileManager.default.setAttributes([.posixPermissions: 0o300], ofItemAtPath: backups.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: backups.path) }

            await model.download()

            await #expect(throws: (any Error).self) { try await automatic.value }
            #expect(model.status.failure?.reason == .backup)
            #expect(!model.backedUpBeforeDownload)
        }
    }

    @Test("A backup cut off while the download waited behind it is not counted on when the download is tried again")
    func cutOffBackupIsNotCountedOn() async throws {
        try await withTemporaryCollection { store in
            let folder = try TemporaryFolder()
            let backups = folder.url
            // On a full disk the core leaves a cut-off file. Here it can write none, so the test alters one.
            // It is old, because a recent one would put off the automatic backup.
            let cutOff = backups.appendingPathComponent("Cut off.colpkg")
            let yesterday = Date(timeIntervalSinceNow: -86_400)
            #expect(FileManager.default.createFile(atPath: cutOff.path, contents: nil, attributes: [.creationDate: yesterday]))
            try await store.addBasicNotes(count: 5_000, toDeck: 1)
            let model = signedIn(store, backupFolder: backups)
            let longSearch = Array(repeating: "re:zzzz.*yyyy", count: 40).joined(separator: " or ")
            // Which of the two backups reaches the core first is not certain.
            for round in 0..<10 {
                try await store.addBasicNotes(count: 1, toDeck: 1)
                try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: backups.path)
                let search = Task.detached { try await store.core.searchNotes(.with { $0.search = longSearch }) }
                let automatic = Task { try await store.backUp(to: backups, force: false) }
                let download = Task { await model.download() }
                try await Task.sleep(for: .milliseconds(10))
                try Data("Cut off \(round)".utf8).write(to: cutOff)
                await download.value
                _ = await automatic.result
                _ = try await search.value
                #expect(model.status.failure?.reason == .backup)

                try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: backups.path)
                model.status = .choosingDirection(.either)
                await model.download()

                #expect(model.status.failure?.reason == .unreachable)
                let made = files(in: backups).filter { $0 != cutOff.lastPathComponent }
                #expect(made.count == 1)
                for file in made { try FileManager.default.removeItem(at: backups.appendingPathComponent(file)) }
                model.status = .choosingDirection(.either)
            }
        }
    }

    @Test("Cancelling while the backup is made keeps this device's collection")
    func cancelDuringTheBackup() async throws {
        try await withTemporaryCollection { store in
            let folder = try TemporaryFolder()
            let backups = folder.url
            try await addSlowToBackUpNotes(to: store)
            let model = signedIn(store, backupFolder: backups)

            let download = Task { await model.download() }
            try await eventually("the backup being written") { !files(in: backups).isEmpty }
            model.cancel()
            await download.value

            #expect(model.status.failure?.reason == .cancelled)
            #expect(!model.backedUpBeforeDownload)
        }
    }

    @Test("An empty collection, or one that is uploaded, needs no backup", arguments: [FullSyncChoice.downloadOnly, .uploadOnly])
    func noBackupWithoutALoss(choice: FullSyncChoice) async throws {
        try await withTemporaryCollection { store in
            let folder = try TemporaryFolder()
            let model = signedIn(store, backupFolder: folder.url)
            model.status = .choosingDirection(choice)

            if choice == .downloadOnly { await model.download() } else { await model.upload() }

            #expect(model.status.failure?.reason == .unreachable)
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.path).isEmpty)
        }
    }

    /// The files in `folder`, the one the core is still writing included.
    private func files(in folder: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    }

    /// Adds notes whose text does not compress, so that writing a backup takes a few hundred milliseconds.
    private func addSlowToBackUpNotes(to store: CollectionStore) async throws {
        let random = try #require(FileHandle(forReadingAtPath: "/dev/urandom"))
        let fields = try (0..<48).map { index in
            let noise = try random.read(upToCount: 1 << 20)
            return ["Question \(index)", try #require(noise).base64EncodedString()]
        }
        _ = try await store.addNotes(ofType: "Basic", fields: fields, toDeck: 1)
    }

    /// Signed in to a server nobody runs, and asked which collection to keep.
    private func signedIn(_ store: CollectionStore, backupFolder: URL) -> SyncModel {
        let account = SyncAccount(server: URL(string: "http://127.0.0.1:1/"), userName: "alice", hostKey: "key")
        let model = SyncModel(store: store, backupFolder: backupFolder, storage: MemoryAccountStorage(account), network: { .unmetered })
        model.status = .choosingDirection(.either)
        return model
    }
}
