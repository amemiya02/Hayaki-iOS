import AnkiCore
import CollectionStore
import Observation
import StudyFeature

/// The cards of a preview, and the one on screen. That card stays, with its
/// own ID and side, until the next one is read: the screen draws them all in
/// one web view, and a page that is taken away has to load again.
@MainActor
@Observable
final class BrowserPreviewModel {
    struct Shown {
        let cardID: Int64
        let noteID: Int64
        let content: CardPreviewContent
        var marked: Bool
        var flag: UInt32
        var showsAnswer: Bool
    }

    private(set) var cardIDs: [Int64]
    private(set) var index = 0
    private(set) var shown: Shown?
    private(set) var failure: String?
    private(set) var answerOnly = false
    /// Whether the shown card is not the chosen one yet.
    private(set) var isMoving = true
    /// Increases whenever `load()` has to run again.
    private(set) var revision = 0
    @ObservationIgnored private let store: CollectionStore

    init(store: CollectionStore, cardIDs: [Int64]) {
        self.store = store
        self.cardIDs = cardIDs
    }

    /// The card on screen, unless the learner has already left it: what a
    /// button or gesture may act on.
    var current: Shown? { isMoving ? nil : shown }

    private var canHideAnswer: Bool { current?.showsAnswer == true && !answerOnly }
    private var canShowAnswer: Bool { current?.showsAnswer == false && !answerOnly }
    var canGoBack: Bool { index > 0 || canHideAnswer }
    var canGoNext: Bool { index + 1 < cardIDs.count || canShowAnswer }

    func goBack() {
        if index > 0 { move(to: index - 1) } else if canHideAnswer { shown?.showsAnswer = false }
    }

    func goNext() {
        if canShowAnswer { shown?.showsAnswer = true } else if index + 1 < cardIDs.count { move(to: index + 1) }
    }

    func setShowsAnswer(_ showsAnswer: Bool) {
        if current != nil { shown?.showsAnswer = showsAnswer }
    }

    func toggleAnswerOnly() {
        answerOnly.toggle()
        shown?.showsAnswer = answerOnly
    }

    func move(to index: Int) {
        self.index = index
        failure = nil
        isMoving = true
        revision += 1
    }

    /// Previews other cards.
    func show(_ cardIDs: [Int64]) {
        self.cardIDs = cardIDs
        move(to: 0)
    }

    /// Takes the cards of a deleted note out of the preview.
    func remove(_ removed: Set<Int64>) {
        cardIDs.removeAll(where: removed.contains)
        if cardIDs.isEmpty { shown = nil } else { move(to: min(index, cardIDs.count - 1)) }
    }

    /// Reads the shown card again after its note was edited.
    func reload() {
        revision += 1
    }

    /// Notes what an action changed on a card, if that card is still shown.
    func update(_ cardID: Int64, _ change: (inout Shown) -> Void) {
        if var card = shown, card.cardID == cardID {
            change(&card)
            shown = card
        }
    }

    func load() async {
        guard cardIDs.indices.contains(index), store.allowsNewProfileWork else { return }
        failure = nil
        let revision = revision
        let id = cardIDs[index]
        let core = store.core
        do {
            let card = try await core.getCard(.with { $0.cid = id })
            let note = try await core.getNote(.with { $0.nid = card.noteID })
            let noteType = try await core.getNotetype(.with { $0.ntid = note.notetypeID })
            let rendered = try await core.renderExistingCard(.with { $0.cardID = id })
            let content = try await CardPreviewContent(rendered: rendered, ordinal: card.templateIdx, note: note, notetype: noteType, core: core)
            guard !Task.isCancelled, revision == self.revision, store.allowsNewProfileWork else { return }
            shown = Shown(
                cardID: id, noteID: card.noteID, content: content,
                marked: note.tags.contains(where: PreviewCardActions.isMarkTag), flag: card.flags & 7,
                showsAnswer: current?.showsAnswer ?? answerOnly
            )
        } catch {
            guard !Task.isCancelled, revision == self.revision, store.allowsNewProfileWork else { return }
            shown = nil
            failure = error.message
        }
        isMoving = false
    }
}
