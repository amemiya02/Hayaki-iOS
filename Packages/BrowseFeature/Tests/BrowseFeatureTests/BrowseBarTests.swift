import AppKit
@testable import BrowseFeature
import CollectionStore
import CollectionTesting
import SwiftUI
import Testing

/// The chips and the row with the count and the order, laid out as on screen.
@MainActor
@Suite("Browse bar", .serialized, .timeLimit(.minutes(1)))
struct BrowseBarTests {
    /// The Mac has no larger text, so a narrow bar stands in for it.
    private static let widths = Array(stride(from: 120.0, through: 500, by: 10))

    @Test("The list keeps its place while the first rows are read, on a change to Notes, and in every order")
    func height() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 12, toDeck: deck)
            let model = CardBrowserModel(store: store)
            let opening = heights(model)

            await model.search()
            #expect(model.state == .loaded)
            #expect(heights(model) == opening)

            let change = Task { await model.setMode(.notes) }
            while model.state == .loaded { await Task.yield() }
            #expect(model.sortColumns.isEmpty)
            #expect(heights(model) == opening)
            await change.value
            #expect(model.state == .loaded)
            #expect(heights(model) == opening)

            await model.setMode(.cards)
            for column in model.sortColumns {
                await model.sortBy(column)
                #expect(heights(model) == opening, "sorted by \(column.label)")
            }
        }
    }

    private func heights(_ model: CardBrowserModel) -> [CGFloat] {
        Self.widths.map { width in
            let bar = BrowseChipBar(model: model).frame(width: width).fixedSize(horizontal: false, vertical: true)
            return NSHostingView(rootView: bar).fittingSize.height
        }
    }
}
