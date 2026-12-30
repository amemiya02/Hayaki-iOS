import DecksFeature
import StudyFeature
import SwiftUI

/// Shows in this window what was asked for from outside the app: the note
/// editor, a deck's options, a file to import, or why a link could not open.
/// While a study session covers the window, the reviewer opens it or says that
/// it waits, since a sheet behind the session would not show. A window the
/// learner is not in leaves the request to the others. Apply it inside
/// `addNoteAction(store:)`, whose action it uses.
struct OutsideRequests: ViewModifier {
    let model: AppModel
    let cover: StudyCover
    var addNoteOpener = AddNoteOpener.shared
    @Environment(\.addNote) private var addNote
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onChange(of: canAddNote, initial: true) { _, canAddNote in
                guard canAddNote, let addNote, addNoteOpener.takeRequest() else { return }
                if cover.isInPlace { cover.open(.addNote(homeDeckID: nil)) } else { addNote() }
            }
            .onChange(of: canOpenOptions) { _, canOpenOptions in
                guard canOpenOptions, let deckID = model.deckPresentation?.deckID else { return }
                model.deckPresentation = nil
                cover.open(.deckOptions(deckID: deckID))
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

    private var canAddNote: Bool {
        addNoteOpener.isRequested && isActive && (!cover.isInPlace || cover.canOpen)
    }

    private var canOpenOptions: Bool {
        model.deckPresentation?.showsOptions == true && isActive && cover.canOpen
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
