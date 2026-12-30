import AppKit
@testable import BrowseFeature
import CollectionStore
import CollectionTesting
@testable import StudyFeature
import SwiftUI
import Testing

/// Browse changes between one and two columns when an iPhone Plus or Pro Max
/// is turned, and when an iPad window is resized.
@MainActor
@Suite("Editing from Browse", .serialized, .timeLimit(.minutes(1)))
struct BrowseEditingTests {
    enum Start: CaseIterable {
        case list, cardInfo, twoColumns
    }

    @Test("Text typed in the note editor stays while Browse changes between one and two columns", arguments: Start.allCases)
    func editorStays(from start: Start) async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            let card = try await store.addBasicCard(front: "tener", back: "to have", inDeck: deck)
            let width = Width()
            width.showsDetailColumn = start == .twoColumns
            let window = BrowseWindow(width: width) {
                BrowseScreen(store: store, sheet: .editing(card), inspectedCard: start == .cardInfo ? CardLink(cardID: card) : nil)
            }
            defer { window.close() }
            try await eventually("the note in the editor") { window.editorFields.contains("tener") }
            window.type("marker ")
            try #require(window.editorFields.contains("marker tener"))

            for _ in 1...2 {
                width.showsDetailColumn.toggle()
                try await eventually("the other columns") { window.showsTwoColumns == width.showsDetailColumn }
                // An editor opened anew shows the saved note after a moment.
                try await Task.sleep(for: .milliseconds(500))
                #expect(window.editorFields.contains("marker tener"))
            }
        }
    }

    /// The card's web view gets the script that reports taps, swipes and keys
    /// only when it is made with controls, and game controllers and shakes
    /// keep the action they were given then. One card view draws every card.
    @Test("The preview beside the list, made while its note is edited, has controls that work once the editor closes")
    func previewMadeUnderTheEditor() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            let card = try await store.addBasicCard(front: "tener", back: "to have", inDeck: deck)
            var edited: Int64? = 1
            let preview = BrowserPreviewScreen(
                store: store, cardIDs: [card], browseEditor: Binding { edited } set: { edited = $0 }
            )
            await preview.model.load()
            let view = preview.card(try #require(preview.model.shown))

            #expect(view.controls != nil)
            view.onCommand?(.edit)
            #expect(edited == 1)

            edited = nil
            view.onCommand?(.edit)
            #expect(edited == card)
        }
    }
}

@MainActor
@Observable
private final class Width {
    var showsDetailColumn = false
}

/// Browse in a window outside every display: a sheet needs one that is open.
@MainActor
private final class BrowseWindow {
    private let window: NSWindow

    init(width: Width, @ViewBuilder _ browse: @escaping () -> BrowseScreen) {
        _ = NSApplication.shared
        window = NSWindow(
            contentRect: NSRect(x: -9000, y: -9000, width: 900, height: 600), styleMask: .borderless, backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Sized(width: width, browse: browse))
        window.orderBack(nil)
    }

    private struct Sized: View {
        let width: Width
        let browse: () -> BrowseScreen
        var body: some View { browse().environment(\.showsBrowseDetailColumn, width.showsDetailColumn) }
    }

    var showsTwoColumns: Bool { !views(NSSplitView.self, in: window.contentView).isEmpty }

    var editorFields: [String] { fields.map(\.stringValue) }

    private var fields: [NSTextField] {
        views(NSTextField.self, in: window.attachedSheet?.contentView).filter(\.isEditable)
    }

    /// Types at the start of the editor's first field.
    func type(_ text: String) {
        guard let field = fields.first else { return }
        window.attachedSheet?.makeFirstResponder(field)
        (field.currentEditor() as? NSTextView)?.insertText(text, replacementRange: NSRange(location: 0, length: 0))
    }

    func close() {
        window.contentView = nil
        window.close()
    }

    private func views<Kind: NSView>(_ kind: Kind.Type, in view: NSView?) -> [Kind] {
        guard let view else { return [] }
        return ((view as? Kind).map { [$0] } ?? []) + view.subviews.flatMap { views(kind, in: $0) }
    }
}
