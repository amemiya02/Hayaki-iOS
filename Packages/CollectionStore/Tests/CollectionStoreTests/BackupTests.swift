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

    @Test("A collection that could not be opened again, as on a full disk, stays readable when a backup fails twice")
    func collectionStaysOpenWhenBackupsFail() async throws {
        try await withTemporaryCollection { store in
            let folder = try TemporaryFolder()
            let backups = folder.url.appendingPathComponent("Backups")
            try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o500])
            try await store.addDeck(named: "Spanish")
            let file = store.location.collectionFile.path
            await #expect(throws: CoreError.self) { try await store.backUp(to: backups, force: false) }
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file)

            await #expect(throws: CoreError.self) { try await store.backUp(to: backups, force: true) }
            #expect(try await store.deckNames() == ["Default", "Spanish"])

            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: backups.path)
            #expect(try await store.backUp(to: backups, force: true))
            #expect(try await store.deckNames() == ["Default", "Spanish"])
        }
    }

    @Test("A requested backup is only left out while the one before it is still there")
    func backupAfterItsFileWasDeleted() async throws {
        try await withTemporaryCollection { store in
            let folder = try TemporaryFolder()
            let backups = folder.url
            try await store.addDeck(named: "Spanish")
            #expect(try await store.backUp(to: backups, force: false))
            #expect(try await !store.backUp(to: backups, force: true))
            #expect(backups.files.count == 1)

            // As in the Files app, to free space.
            try FileManager.default.removeItem(at: #require(backups.files.first))
            #expect(try await store.backUp(to: backups, force: true))

            let package = try #require(backups.files.first)
            try await store.restore(package)
            #expect(try await store.deckNames() == ["Default", "Spanish"])
        }
    }

    @Test("An older backup does not stand in for one that was deleted while it was written")
    func backupDeletedWhileWritten() async throws {
        try await withTemporaryCollection { store in
            let notes = try await store.addSlowToBackUpNotes()
            let folder = try TemporaryFolder()
            let backups = folder.url
            let older = backups.appendingPathComponent("Older.colpkg")
            // Old enough not to put off the automatic backup.
            let yesterday = Date(timeIntervalSinceNow: -86_400)
            #expect(FileManager.default.createFile(atPath: older.path, contents: Data("older".utf8), attributes: [.creationDate: yesterday]))
            let automatic = Task { try await store.backUp(to: backups, force: false) }
            try await eventually("the backup being written") { backups.files.count == 2 }
            try FileManager.default.removeItem(at: #require(backups.files.first { $0.lastPathComponent != older.lastPathComponent }))
            #expect(try await automatic.value)

            #expect(try await store.backUp(to: backups, force: true))

            try await store.restore(#require(backups.files.first { $0.lastPathComponent != older.lastPathComponent }))
            #expect(try await store.noteIDs() == notes)
        }
    }

    @Test("A requested backup that waited for an automatic one does not count on it if that fails")
    func automaticBackupFailsMeanwhile() async throws {
        try await withTemporaryCollection { store in
            let notes = try await store.addSlowToBackUpNotes()
            let folder = try TemporaryFolder()
            let backups = folder.url
            let automatic = Task { try await store.backUp(to: backups, force: false) }
            try await eventually("the backup being written") { !backups.files.isEmpty }
            // The core lists the folder once the file is written, and fails.
            try FileManager.default.setAttributes([.posixPermissions: 0o300], ofItemAtPath: backups.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: backups.path) }

            await #expect(throws: CoreError.self) { try await store.backUp(to: backups, force: true) }

            await #expect(throws: CoreError.self) { try await automatic.value }
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: backups.path)
            #expect(try await store.backUp(to: backups, force: true))
            try await store.restore(#require(backups.files.max { $0.lastPathComponent < $1.lastPathComponent }))
            #expect(try await store.noteIDs() == notes)
        }
    }

    @Test("A failed automatic backup is never counted on, even if one is requested while both wait for a long call")
    func backupsAskedForTogether() async throws {
        try await withTemporaryCollection { store in
            let folder = try TemporaryFolder()
            let backups = folder.url
            let cutOff = try backups.addCutOffBackup()
            try await store.addBasicNotes(count: 5_000, toDeck: 1)
            let longSearch = Array(repeating: "re:zzzz.*yyyy", count: 40).joined(separator: " or ")
            // Which of the two reaches the core first is not certain.
            for round in 0..<10 {
                try await store.addBasicNotes(count: 1, toDeck: 1)
                try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: backups.path)
                let search = Task { try await store.core.searchNotes(.with { $0.search = longSearch }) }
                let automatic = Task { try await store.backUp(to: backups, force: false) }
                let requested = Task { try await store.backUp(to: backups, force: true) }
                try await Task.sleep(for: .milliseconds(10))
                try Data("Cut off \(round)".utf8).write(to: cutOff)

                await #expect(throws: CoreError.self) { try await requested.value }
                #expect(await (try? automatic.value) != true)
                _ = try await search.value

                try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: backups.path)
                #expect(try await store.backUp(to: backups, force: true))
                // A recent one would put off the next automatic backup.
                for file in backups.files where file.lastPathComponent != cutOff.lastPathComponent {
                    try FileManager.default.removeItem(at: file)
                }
            }
        }
    }

    @Test("Replacing the collection does not hide that an automatic backup failed")
    func replaceDuringAFailingBackup() async throws {
        try await withTemporaryCollection { store in
            let folder = try TemporaryFolder()
            let backups = folder.url
            // The core can list the folder, but not write in it.
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: backups.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: backups.path) }
            try await store.addSlowToBackUpNotes()
            // From before the core copies the collection until after it.
            for delay in 0..<20 {
                try await store.addBasicNotes(count: 1, toDeck: 1)
                let automatic = Task { try await store.backUp(to: backups, force: false) }
                try await Task.sleep(for: .milliseconds(delay))
                try await store.replace { _, _ in }
                #expect(await (try? automatic.value) != true)
            }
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

    /// Adds a file like the one the core leaves on a full disk, too old to put off an automatic backup.
    func addCutOffBackup() throws -> URL {
        let file = appendingPathComponent("Cut off.colpkg")
        let yesterday = Date(timeIntervalSinceNow: -86_400)
        #expect(FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.creationDate: yesterday]))
        return file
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
