import SwiftUI

extension View {
    /// Marks a screen as an editor of `store` for as long as it is open, so
    /// that a link or reminder for another profile waits instead of closing it
    /// with unsaved edits. Goes on the screen's outermost view, which stays
    /// while the editor shows further screens or sheets of its own.
    public func keepingCollectionOpen(_ store: CollectionStore) -> some View {
        modifier(CollectionKeeper(store: store))
    }
}

private struct CollectionKeeper: ViewModifier {
    let store: CollectionStore
    @State private var editor = OpenScreen()

    func body(content: Content) -> some View {
        content
            .onAppear { editor.open(in: store.openEditors) }
            .onDisappear { editor.close() }
    }
}
