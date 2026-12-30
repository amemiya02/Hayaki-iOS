import AnkiCore
import AnkiProto
import Foundation

extension CollectionStore {
    /// Saves a backup through Anki's core and waits for the file to be written.
    /// Returns false when the collection hasn't changed or it was backed up
    /// within the configured interval. A forced backup bypasses the interval
    /// and holds up every other call until it is written, because the caller
    /// may be about to replace the collection. An automatic one does not.
    @discardableResult
    public func backUp(to folder: URL, force: Bool) async throws -> Bool {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let request = Anki_Collection_CreateBackupRequest.with {
            $0.backupFolder = folder.path
            $0.force = force
            $0.waitForCompletion = true
        }
        return force ? try await core.createBackup(request).val : try await core.createBackupInBackground(request)
    }
}
