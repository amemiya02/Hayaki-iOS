import Observation

/// Notices when the learner asks to add a note from outside the app (the
/// Home Screen quick action, or the App Shortcut from Spotlight and Siri), so
/// the app can open the note editor once the active profile's collection is
/// showing.
@MainActor
@Observable
public final class AddNoteOpener {
    public static let shared = AddNoteOpener()

    /// The type of the Add Note Home Screen quick action, as declared under
    /// `UIApplicationShortcutItems` in the app's Info.plist.
    public static let quickActionType = "io.github.amemiya02.hayaki.add-note"

    /// The learner asked to add a note and the editor has not opened for it yet.
    public var isRequested: Bool { requestedAt != nil }
    /// When the learner asked for that.
    private(set) var requestedAt: ContinuousClock.Instant?

    public init() {}

    /// Opens the note editor as soon as the app can show it.
    public func request() {
        requestedAt = requestedAt ?? .now
    }

    /// Handles a Home Screen quick action. Returns whether it was one of
    /// Hayaki's.
    @discardableResult
    public func open(quickActionType type: String) -> Bool {
        guard type == Self.quickActionType else { return false }
        request()
        return true
    }

    /// Clears the request, returning whether there was one.
    public func takeRequest() -> Bool {
        defer { requestedAt = nil }
        return isRequested
    }
}
