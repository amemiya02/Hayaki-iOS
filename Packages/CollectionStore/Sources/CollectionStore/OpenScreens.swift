import Foundation
import Observation

/// The screens of one kind that are open, over all the app's windows.
@MainActor
@Observable
public final class OpenScreens {
    private var ids: Set<UUID> = []
    public var isEmpty: Bool { ids.isEmpty }

    nonisolated init() {}

    fileprivate func insert(_ id: UUID) { ids.insert(id) }
    fileprivate func remove(_ id: UUID) { ids.remove(id) }
}

/// One screen's entry among the `OpenScreens`. It ends with this object at the
/// latest: a window closed on iPad may take its screens along without a word,
/// and the app would then count them as open until it starts again.
@MainActor
public final class OpenScreen {
    private let id = UUID()
    private var screens: OpenScreens?

    public init() {}

    public func open(in screens: OpenScreens) {
        if self.screens !== screens { close() }
        self.screens = screens
        screens.insert(id)
    }

    public func close() {
        screens?.remove(id)
        screens = nil
    }

    isolated deinit { close() }
}
