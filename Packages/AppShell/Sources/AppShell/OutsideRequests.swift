import DecksFeature
import StudyFeature
import SwiftUI

/// Shows in this window what was asked for from outside the app: the note
/// editor, a deck's options, a file to import, or why a link could not open.
/// While a study session covers the window, the reviewer opens it or says that
/// it waits, since a sheet behind the session would not show. The reviewer
/// opens one screen at a time, so what waits for it opens in the order it
/// came. A window the learner is not in leaves the request to the others.
/// Apply it inside `addNoteAction(store:)`, whose action it uses.
struct OutsideRequests: ViewModifier {
    let model: AppModel
    let cover: StudyCover
    var addNoteOpener = AddNoteOpener.shared
    /// Whether the reviewer was asked for a screen and does not show it yet.
    @State private var reviewerIsOpening = false
    @Environment(\.addNote) private var addNote
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onChange(of: nextScreen, initial: true) { _, nextScreen in
                switch nextScreen {
                case .noteEditor:
                    guard let addNote, addNoteOpener.takeRequest() else { return }
                    if cover.isInPlace { openInReviewer(.addNote(homeDeckID: nil)) } else { addNote() }
                case .options(let deckID):
                    // A window side by side with this one may have opened them by now.
                    guard model.deckPresentation?.deckID == deckID else { return }
                    model.deckPresentation = nil
                    openInReviewer(.deckOptions(deckID: deckID))
                case nil:
                    break
                }
            }
            .onChange(of: cover.canOpen) { _, canOpen in
                if !canOpen { reviewerIsOpening = false }
            }
            .onChange(of: model.importsWaitingForStudy.map(\.id), initial: true) {
                let fileNames = model.importsWaitingForStudy.map(\.fileName)
                cover.notice = fileNames.isEmpty ? nil : .importWaits(fileNames: fileNames)
            }
            .onChange(of: canImport, initial: true) { _, canImport in
                if canImport { Task { await model.routeWaitingImport(besideStudy: true) } }
            }
            .onChange(of: errorForReviewer, initial: true) { _, error in
                guard let error else { return }
                model.deckLinkError = nil
                cover.notice = .problem(error)
            }
            .alert(
                Text("Could Not Open Deck", bundle: .module),
                isPresented: Binding(
                    get: { model.deckLinkError != nil && !cover.isInPlace },
                    set: { if !$0 { model.deckLinkError = nil } }
                )
            ) {
                Button { model.deckLinkError = nil } label: { Text("OK", bundle: .module) }
            } message: {
                Text(verbatim: model.deckLinkError ?? "")
            }
    }

    private var isActive: Bool { scenePhase == .active }

    private enum Screen: Equatable {
        case noteEditor
        case options(deckID: Int64)
    }

    /// The screen to open now: of those asked for, the one that came first.
    private var nextScreen: Screen? {
        guard isActive, !cover.isInPlace || cover.canOpen && !reviewerIsOpening else { return nil }
        // Without a session, the deck list opens the options itself.
        if cover.isInPlace, let request = model.deckPresentation, request.showsOptions, let deckID = request.deckID,
           addNoteOpener.requestedAt.map({ model.deckLinkRequestedAt < $0 }) ?? true {
            return .options(deckID: deckID)
        }
        return addNoteOpener.isRequested ? .noteEditor : nil
    }

    private func openInReviewer(_ destination: ReviewerDestination) {
        reviewerIsOpening = true
        cover.open(destination)
    }

    /// A session that is closing leaves the error to the alert after it.
    private var errorForReviewer: String? {
        isActive && cover.isPresented ? model.deckLinkError : nil
    }

    /// Whether the session that holds up an import is in another window.
    private var canImport: Bool {
        !model.importsWaitingForStudy.isEmpty && model.hasImportToShow && isActive && !cover.isInPlace
    }
}
