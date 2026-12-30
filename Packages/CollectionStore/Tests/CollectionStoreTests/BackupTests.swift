import AnkiCore
import CollectionStore
import CollectionTesting
import Foundation
import Testing

@Suite("Backups", .timeLimit(.minutes(1)))
struct BackupTests {
    @Test("While an automatic backup is written the collection can be read, and the backup restores it")
    func readDuringAutomaticBackup() async throws {
        try await withTemporaryCollection { store in
            let notes = try await store.addSlowToBackUpNotes()
            let folder = try TemporaryFolder()
            let backups = folder.url
            let clock = ContinuousClock()
            let backup = Task {
                let created = try await store.backUp(to: backups, force: false)
                return (created, clock.now)
            }
            try await eventually("the backup being written") { !backups.files.isEmpty }

            _ = try await store.core.schedTimingToday()
            let answered = clock.now

            let (created, written) = try await backup.value
            #expect(created)
            #expect(answered < written)

            let package = try #require(backups.files.first)
            #expect(backups.files.count == 1)
            try await store.addBasicNotes(count: 1, toDeck: 1)
            try await store.restore(package)
            #expect(try await store.noteIDs() == notes)
        }
    }

    @Test("Closing the collection waits for the backup being written")
    func closeDuringAutomaticBackup() async throws {
        let folder = try TemporaryFolder()
        let backups = folder.url.appendingPathComponent("Backups")
        let store = try await CollectionStore.open(
            at: CollectionLocation(folder: folder.url.appendingPathComponent("Collection")), core: CoreClient(language: "en")
        )
        try await store.addSlowToBackUpNotes()
        let backup = Task { try await store.backUp(to: backups, force: false) }
        try await eventually("the backup being written") { !backups.files.isEmpty }

        try await store.close()

        // The core writes under the file's final name, so only its size tells.
        let size = try backups.files.first?.size
        #expect(try await backup.value)
        #expect(try backups.files.first?.size == size)
    }

    @Test("A backup that could not be written is made the next time one is asked for")
    func backupAfterAFailedOne() async throws {
        try await withTemporaryCollection { store in
            let folder = try TemporaryFolder()
            let backups = folder.url.appendingPathComponent("Backups")
            // The folder is there, but the core cannot write in it.
            try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o500])
            try await store.addDeck(named: "Spanish")
            for _ in 0..<2 {
                await #expect(throws: CoreError.self) { try await store.backUp(to: backups, force: true) }
            }

            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: backups.path)
            #expect(try await store.backUp(to: backups, force: true))

            let package = try #require(backups.files.first)
            try await store.restore(package)
            #expect(try await store.deckNames() == ["Default", "Spanish"])
        }
    }
}

private extension URL {
    /// The files in this folder, the one the core is still writing included.
    var files: [URL] {
        (try? FileManager.default.contentsOfDirectory(at: self, includingPropertiesForKeys: nil)) ?? []
    }

    var size: Int? {
        get throws { try FileManager.default.attributesOfItem(atPath: path)[.size] as? Int }
    }
}

private extension CollectionStore {
    /// Adds notes whose text does not compress, so that writing a backup takes a few hundred milliseconds.
    @discardableResult
    func addSlowToBackUpNotes() async throws -> [Int64] {
        let random = try #require(FileHandle(forReadingAtPath: "/dev/urandom"))
        let fields = try (0..<48).map { index in
            let noise = try random.read(upToCount: 1 << 20)
            return ["Question \(index)", try #require(noise).base64EncodedString()]
        }
        return try await addNotes(ofType: "Basic", fields: fields, toDeck: 1)
    }

    func restore(_ package: URL) async throws {
        try await replace { core, location in
            try await core.importCollectionPackage(.with {
                $0.colPath = location.collectionFile.path
                $0.backupPath = package.path
                $0.mediaFolder = location.mediaFolder.path
                $0.mediaDb = location.mediaDatabase.path
            })
        }
    }
}
