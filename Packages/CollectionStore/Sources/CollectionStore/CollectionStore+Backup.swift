import AnkiCore
import AnkiProto
import Foundation

extension CollectionStore {
    /// Saves a backup through Anki's core and waits for the file to be written.
    /// A forced backup bypasses the configured interval and holds up every
    /// other call until it is written, because the caller may be about to
    /// replace the collection. An automatic one does not.
    ///
    /// Returns false when no backup was needed. After a forced one that means
    /// that `folder` still holds a complete backup of the collection as it is.
    ///
    /// Backups are made one at a time. The core reports a failure only to the
    /// first call that asks, and beginning a second backup asks too: the one
    /// that failed would then pass for complete.
    @discardableResult
    public func backUp(to folder: URL, force: Bool) async throws -> Bool {
        let backup = latestBackupTask.withLock { latest in
            let task = Task { [latest] in
                _ = await latest?.result
                return try await self.makeBackup(to: folder, force: force)
            }
            latest = task
            return task
        }
        return try await backup.value
    }

    private func makeBackup(to folder: URL, force: Bool) async throws -> Bool {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let request = Anki_Collection_CreateBackupRequest.with {
            $0.backupFolder = folder.path
            $0.force = force
            $0.waitForCompletion = true
        }
        let earlier = CompletedBackup.files(in: folder)
        let modified = try await core.collectionModifiedTime()
        var created = force ? try await core.createBackup(request).val : try await core.createBackupInBackground(request)
        if !created, force, lastBackup.withLock({ $0?.holds(modified, in: folder) }) != true {
            // The core only knows that it began one.
            defer { signal(.everything) }
            try await core.createBackupAgain(request)
            created = true
        }
        if created {
            let written = CompletedBackup.files(in: folder).filter { earlier[$0.key] != $0.value }
            let backup = CompletedBackup(modified: modified, files: written)
            lastBackup.withLock { $0 = backup }
        }
        return created
    }
}

/// The last backup that was written to the end.
struct CompletedBackup {
    /// The collection's modified time when it was made.
    let modified: Int64
    /// The files written meanwhile, by name, and when they were last modified.
    /// The core does not tell which one is the backup. Empty if it was deleted
    /// before it was complete.
    let files: [String: Date]

    /// Whether this is a backup of the collection as modified at `time`, and
    /// is still in `folder` as it was written.
    func holds(_ time: Int64, in folder: URL) -> Bool {
        let present = Self.files(in: folder)
        return modified == time && !files.isEmpty && files.allSatisfy { present[$0.key] == $0.value }
    }

    /// What is in `folder`, or nothing if it cannot be read.
    static func files(in folder: URL) -> [String: Date] {
        let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
        return (files ?? []).reduce(into: [:]) { dates, file in
            dates[file.lastPathComponent] = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        }
    }
}
