import Foundation

/// A note being added, as the editor keeps it on disk.
struct SavedDraft: Codable {
    let notetypeID: Int64
    let deckID: Int64
    let fields: [Field]
    let tags: [String]
    /// The image and masks of an image occlusion note; nil for other note types.
    let occlusion: Occlusion?

    struct Field: Codable {
        let name: String
        let content: String
    }

    struct Occlusion: Codable {
        let image: Data?
        let masks: [Mask]
        let occludesInactive: Bool
    }

    struct Mask: Codable {
        let ordinal: UInt32
        /// The core's own message.
        let shape: Data
    }
}

/// Where a profile keeps the note being added, since iOS may end the app while
/// the learner is elsewhere: one file beside the collection. Of several
/// windows with a note of their own, the first to save has the file until its
/// editor is done with it, so no window shows or removes another's note.
@MainActor
final class DraftFile {
    private static var inUse: Set<URL> = []
    private let url: URL
    private var isMine = false

    init(folder: URL) {
        url = folder.appendingPathComponent("AddNoteDraft.plist")
    }

    func read() -> SavedDraft? {
        guard isAvailable, let data = try? Data(contentsOf: url),
              let draft = try? PropertyListDecoder().decode(SavedDraft.self, from: data) else { return nil }
        take()
        return draft
    }

    func write(_ draft: SavedDraft) {
        guard isAvailable, let data = try? PropertyListEncoder().encode(draft) else { return }
        take()
        try? data.write(to: url, options: .atomic)
    }

    func remove() {
        guard isMine else { return }
        try? FileManager.default.removeItem(at: url)
        release()
    }

    private var isAvailable: Bool { isMine || !Self.inUse.contains(url) }

    private func take() {
        Self.inUse.insert(url)
        isMine = true
    }

    private func release() {
        if isMine { Self.inUse.remove(url) }
        isMine = false
    }

    isolated deinit { release() }
}
