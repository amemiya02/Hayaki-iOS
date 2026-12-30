import Foundation

extension ExtensionBridge {
    /// Deletes the notes shared to a profile that it has not taken in, for
    /// when the profile itself is deleted.
    public func removeInbox(for profileID: UUID) throws {
        do {
            try FileManager.default.removeItem(at: inbox(for: profileID))
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            // Nothing was ever shared to it.
        }
    }
}
