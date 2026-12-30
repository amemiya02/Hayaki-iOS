import AnkiCore
import CollectionStore
import NoteEditorFeature
import StudyFeature
import SwiftUI

struct BrowserPreviewScreen: View {
    let store: CollectionStore
    let cardIDs: [Int64]
    /// Set where the preview sits beside the Browse list (iPad) rather than
    /// in a sheet: the card whose note Browse edits. The preview goes when
    /// the window gets narrow, and an editor of its own would go with it.
    /// It then has no Done button and never dismisses itself.
    let browseEditor: Binding<Int64?>?
    @State private(set) var model: BrowserPreviewModel
    @State private var replay: UUID?
    @State private var editingCard: EditingCard?
    @State private var controls = PreviewControls()
    /// The gesture settings the card view read, and which card view that is.
    /// It reads them once, and its game controller and shake actions keep the
    /// controls they began with, so it is made again when either changed.
    @State private var gestures: ReviewerPreferences?
    @State private var cardView = 0
    @State private var busy = false
    @State private var actionFailure: String?
    @Environment(\.dismiss) private var dismiss

    init(store: CollectionStore, cardIDs: [Int64], browseEditor: Binding<Int64?>? = nil) {
        self.store = store
        self.cardIDs = cardIDs
        self.browseEditor = browseEditor
        _model = State(initialValue: BrowserPreviewModel(store: store, cardIDs: cardIDs))
    }

    private var isEmbedded: Bool { browseEditor != nil }
    private var isEditing: Bool { editingCard != nil || browseEditor?.wrappedValue != nil }
    private var inputEnabled: Bool { !isEditing && !busy && store.allowsNewProfileWork }

    var body: some View {
        NavigationStack {
            Group {
                if let shown = model.shown {
                    card(shown).id(cardView)
                } else if let failure = model.failure {
                    ContentUnavailableView {
                        Text("Could Not Preview Card", bundle: .module)
                    } description: {
                        Text(failure)
                    }
                } else {
                    ProgressView()
                }
            }
            .navigationTitle(Text("Preview", bundle: .module))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if !isEmbedded {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { dismiss() } label: { Text("Done", bundle: .module) }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    actions.disabled(model.current == nil || !inputEnabled)
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Button { perform(.previous) } label: {
                        Label {
                            Text("Previous Card", bundle: .module)
                        } icon: { Image(systemName: "chevron.left") }
                        .labelStyle(.iconOnly)
                    }
                    .disabled(!model.canGoBack)
                    Spacer()
                    let showsAnswer = model.shown?.showsAnswer ?? model.answerOnly
                    Button { model.setShowsAnswer(!showsAnswer) } label: {
                        showsAnswer ? Text("Show Question", bundle: .module) : Text("Show Answer", bundle: .module)
                    }
                    .disabled(model.current == nil || model.answerOnly)
                    Spacer()
                    Button { perform(.next) } label: {
                        Label {
                            Text("Next Card", bundle: .module)
                        } icon: { Image(systemName: "chevron.right") }
                        .labelStyle(.iconOnly)
                    }
                    .disabled(!model.canGoNext)
                }
                .buttonStyle(.bordered)
                .disabled(!inputEnabled)
                .padding()
                .background(.bar)
            }
            .task(id: model.revision) { await model.load() }
            .onChange(of: cardIDs) { model.show(cardIDs) }
            .onChange(of: isEditing) { if !isEditing { model.reload() } }
            .onAppear {
                let savedControls = PreviewControls.load()
                let savedGestures = ReviewerPreferences.load()
                if let gestures, gestures != savedGestures || controls != savedControls { cardView += 1 }
                controls = savedControls
                gestures = savedGestures
            }
            .sheet(item: $editingCard) { card in
                NoteEditorScreen(store: store, editingCardID: card.id) {
                    model.remove(card.siblingIDs)
                    if model.cardIDs.isEmpty { dismiss() }
                }
            }
            .alert(
                Text("Could Not Update Card", bundle: .module),
                isPresented: Binding(get: { actionFailure != nil }, set: { if !$0 { actionFailure = nil } })
            ) {
                Button(role: .cancel) { actionFailure = nil } label: { Text("OK", bundle: .module) }
            } message: {
                Text(actionFailure ?? "")
            }
        }
    }

    /// The card always has its controls, also under an open editor, where
    /// `perform` ignores them: a web view made without them would never report
    /// a tap, swipe or key.
    func card(_ shown: BrowserPreviewModel.Shown) -> CardPreviewView {
        CardPreviewView(
            content: shown.content, showsAnswer: shown.showsAnswer, mediaFolder: store.location.mediaFolder,
            cardID: shown.cardID, controls: controls, replay: replay,
            onCommand: perform, onReveal: { model.setShowsAnswer(true) }
        )
    }

    private var actions: some View {
        Menu {
            Button { perform(.edit) } label: {
                Label { Text("Edit Note", bundle: .module) } icon: { Image(systemName: "square.and.pencil") }
            }
            Button { perform(.mark) } label: {
                if model.shown?.marked == true {
                    Label { Text("Unmark Note", bundle: .module) } icon: { Image(systemName: "star.slash") }
                } else {
                    Label { Text("Mark Note", bundle: .module) } icon: { Image(systemName: "star") }
                }
            }
            Menu {
                ForEach([PreviewCommand.clearFlag] + PreviewCommand.coloredFlags, id: \.self) { command in
                    Button { perform(command) } label: {
                        Label(command.title, systemImage: (model.shown?.flag ?? 0) == command.flag ? "checkmark" : "flag")
                    }
                }
            } label: {
                Label { Text("Flag", bundle: .module) } icon: { Image(systemName: "flag") }
            }
            Button { perform(.answerOnly) } label: {
                Label(PreviewCommand.answerOnly.title, systemImage: model.answerOnly ? "checkmark.square" : "square")
            }
            Button { perform(.replayMedia) } label: {
                Label(PreviewCommand.replayMedia.title, systemImage: "speaker.wave.2")
            }
        } label: {
            Label {
                Text("Preview Options", bundle: .module)
            } icon: { Image(systemName: "ellipsis.circle") }
        }
    }

    private func perform(_ command: PreviewCommand) {
        guard inputEnabled else { return }
        switch command {
        case .previous: model.goBack()
        case .next: model.goNext()
        default:
            guard let card = model.current else { return }
            let cardID = card.cardID
            switch command {
            case .edit:
                if let browseEditor {
                    browseEditor.wrappedValue = cardID
                    return
                }
                mutate {
                    let siblings = try await store.core.cardsOfNote(.with { $0.nid = card.noteID })
                    guard store.allowsNewProfileWork else { return }
                    editingCard = EditingCard(id: cardID, siblingIDs: Set(siblings.cids))
                }
            case .answerOnly: model.toggleAnswerOnly()
            case .replayMedia: replay = UUID()
            case .mark:
                mutate {
                    let marked = try await PreviewCardActions.toggleMark(cardID: cardID, in: store)
                    model.update(cardID) { $0.marked = marked }
                }
            default:
                if let flag = command.flag {
                    mutate {
                        let flag = try await PreviewCardActions.toggleFlag(flag, cardID: cardID, in: store)
                        model.update(cardID) { $0.flag = flag }
                    }
                }
            }
        }
    }

    private func mutate(_ operation: @escaping @MainActor () async throws -> Void) {
        busy = true
        Task {
            defer { busy = false }
            do {
                try await operation()
            } catch {
                actionFailure = error.localizedDescription
            }
        }
    }

    private struct EditingCard: Identifiable {
        let id: Int64
        let siblingIDs: Set<Int64>
    }
}
