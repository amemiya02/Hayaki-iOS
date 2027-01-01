import CollectionStore
import HayakiAppearance
import SwiftUI

/// Deck options presented from the deck list. Edits are applied when saved.
public struct DeckOptionsScreen: View {
    @State private var model: DeckOptionsModel
    @State private var isSaving = false
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    public init(store: CollectionStore, deckID: Int64) {
        self.init(model: DeckOptionsModel(store: store, deckID: deckID))
    }

    init(model: DeckOptionsModel) {
        _model = State(initialValue: model)
    }

    public var body: some View {
        NavigationStack {
            content
                .navigationTitle(Text("Deck Options", bundle: .module))
                .navigationSubtitle(Text(verbatim: model.deckName))
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar { toolbar }
        }
        .interactiveDismissDisabled(model.hasChanges || model.isOptimizingFSRS)
        .keepingCollectionOpen(model.store)
        .onDisappear { model.cancelFSRSOptimization() }
        .task {
            // Only the first time: loading again would discard edits.
            if model.state == .loading { await model.load() }
        }
        .alert(
            Text("Could Not Save Deck Options", bundle: .module),
            isPresented: Binding { model.saveError != nil && !isSaving } set: { _ in model.dismissSaveError() }
        ) {
            Button(role: .cancel) {} label: { Text("OK", bundle: .module) }
        } message: {
            Text(verbatim: model.saveError ?? "")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView()
        case .failed(let message):
            ContentUnavailableView {
                Label {
                    Text("Could Not Show Deck Options", bundle: .module)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
            } description: {
                Text(verbatim: message)
            } actions: {
                Button {
                    Task { await model.load() }
                } label: {
                    Text("Try Again", bundle: .module)
                }
            }
        case .loaded:
            Group {
                if query.isEmpty {
                    firstPage
                } else {
                    OptionSearchResults(model: model, query: query) { save(applyingToSubdecks: true) }
                }
            }
            .disabled(isSaving)
            #if os(iOS)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search Deck Options", bundle: .module))
            // Save and Cancel stay in reach while options are searched and changed.
            .searchPresentationToolbarBehavior(.avoidHidingContent)
            #else
            .searchable(text: $query, prompt: Text("Search Deck Options", bundle: .module))
            #endif
        }
    }

    /// The options people change most, then a row for each page of the others.
    private var firstPage: some View {
        Form {
            ForEach(OptionSection.firstPage, id: \.self) { section in
                let options = model.options(in: section)
                if !options.isEmpty {
                    OptionSectionView(model: model, section: section, options: options) { save(applyingToSubdecks: true) }
                }
            }
            Section {
                ForEach(OptionPage.allCases, id: \.self) { page in
                    if page != .fsrsParameters || model.fsrsEnabled {
                        link(to: page)
                    }
                }
            }
            Section {
                Link(destination: URL(string: "https://docs.ankiweb.net/deck-options.html")!) {
                    Text("Deck Options Help", bundle: .module)
                }
                .disabled(model.isOptimizingFSRS)
            }
        }
        .hayakiScrollBackground()
    }

    private func link(to page: OptionPage) -> some View {
        NavigationLink {
            OptionPageScreen(model: model, page: page) { save(applyingToSubdecks: true) }
                .disabled(isSaving)
                .toolbar { toolbar }
        } label: {
            LabeledContent {
                Text(verbatim: model.summary(of: page))
                    .hayakiNumeric()
                    .foregroundStyle(SemanticColor.secondaryInk)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(page.title)
                    // What keeps Save off is named here too, not only on its page.
                    if page == .fsrsParameters, let error = model.fsrsParameterError {
                        Text(verbatim: error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            CancelButton(hasChanges: model.hasChanges) { dismiss() }
                .disabled(model.isOptimizingFSRS || isSaving)
        }
        ToolbarItem(placement: .confirmationAction) {
            if isSaving {
                ProgressView()
            } else {
                Button {
                    save()
                } label: {
                    Text("Save", bundle: .module)
                }
                .disabled(!model.hasChanges || !model.canSave)
            }
        }
    }

    private func save(applyingToSubdecks: Bool = false) {
        isSaving = true
        Task {
            let saved = await model.save(applyingToSubdecks: applyingToSubdecks)
            isSaving = false
            if saved { dismiss() }
        }
    }
}

/// Closes the sheet from any of its pages, and asks first when there is something to lose.
private struct CancelButton: View {
    let hasChanges: Bool
    let close: () -> Void
    @State private var confirmingDiscard = false

    var body: some View {
        Button {
            if hasChanges { confirmingDiscard = true } else { close() }
        } label: {
            Text("Cancel", bundle: .module)
        }
        .confirmationDialog(
            Text("Discard your changes to these deck options?", bundle: .module),
            isPresented: $confirmingDiscard,
            titleVisibility: .visible
        ) {
            Button(role: .destructive, action: close) {
                Text("Discard Changes", bundle: .module)
            }
            Button(role: .cancel) {} label: {
                Text("Keep Editing", bundle: .module)
            }
        }
    }
}
