import AppKit
@testable import BrowseFeature
import CollectionStore
import CollectionTesting
import SwiftUI
import Testing

/// The swipes of Browse's rows, as the Mac's list reports them.
@MainActor
@Suite("Row swipes", .serialized, .timeLimit(.minutes(1)))
struct RowSwipeTests {
    @Test("A row swipes to a named Flag, or to Suspend and Delete, and Delete does not take the row away by itself")
    func swipes() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            let perro = try await store.addBasicCard(front: "perro", back: "dog", inDeck: deck)
            let list = BrowseList(store: store)
            defer { list.close() }

            try await eventually("the row's swipes") { list.titles(.trailing).count == 2 }
            #expect(list.titles(.leading) == ["Red flag"])
            #expect(list.titles(.trailing) == ["Suspend", "Delete…"])
            #expect(list.actions(.trailing).allSatisfy { $0.style == .regular })

            // Another screen flags and suspends the card.
            let model = CardBrowserModel(store: store)
            await model.search()
            await model.perform(.flag(.red), on: [perro])
            await model.perform(.suspend, on: [perro])
            try await eventually("the new state") { list.titles(.trailing) == ["Unsuspend", "Delete…"] }
            #expect(list.titles(.leading) == ["No Flag"])
        }
    }
}

/// Browse in a window outside every display.
@MainActor
private final class BrowseList {
    private let window: NSWindow

    init(store: CollectionStore) {
        _ = NSApplication.shared
        window = NSWindow(
            contentRect: NSRect(x: -9000, y: -9000, width: 400, height: 600), styleMask: .borderless, backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: BrowseScreen(store: store))
        window.orderBack(nil)
    }

    func titles(_ edge: NSTableView.RowActionEdge) -> [String] { actions(edge).map(\.title) }

    /// What a swipe on the first row shows, from left to right.
    func actions(_ edge: NSTableView.RowActionEdge) -> [NSTableViewRowAction] {
        guard let table = tables(in: window.contentView).first, table.numberOfRows > 0 else { return [] }
        return table.delegate?.tableView?(table, rowActionsForRow: 0, edge: edge) ?? []
    }

    func close() {
        window.contentView = nil
        window.close()
    }

    private func tables(in view: NSView?) -> [NSTableView] {
        guard let view else { return [] }
        return ((view as? NSTableView).map { [$0] } ?? []) + view.subviews.flatMap(tables)
    }
}
