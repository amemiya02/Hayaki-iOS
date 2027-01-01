@testable import AppShell
import CollectionStore
import CollectionTesting
import DecksFeature
import ExtensionBridge
import Foundation
import PackagesFeature
@testable import StudyFeature
import SwiftUI
import Testing

/// A study session covers the whole window, so nothing opened behind it shows.
@MainActor
@Suite("What is asked for from outside the app during a study session", .serialized, .timeLimit(.minutes(1)))
struct OutsideRequestsTests {
    @Test("Add Note opens the window's own editor when no session covers it")
    func addNote() async throws {
        try await withWindow { window in
            window.opener.request()
            try await eventually("the editor open") { window.editorsOpened == 1 }
            #expect(!window.opener.isRequested)
            #expect(window.cover.destination == nil)
        }
    }

    @Test("Add Note during a session opens over it, after the screen that is already there")
    func addNoteDuringASession() async throws {
        try await withWindow { window in
            window.beginStudying()
            window.cover.reviewerIsFree = false
            window.opener.request()
            try await Task.sleep(for: .milliseconds(200))
            #expect(window.opener.isRequested, "It waits, and is not lost")

            window.cover.reviewerIsFree = true
            try await eventually("the editor asked for") { window.cover.destination == .addNote(homeDeckID: nil) }
            #expect(!window.opener.isRequested)
            #expect(window.editorsOpened == 0)
        }
    }

    @Test("Add Note as a session closes opens the window's own editor once the session has gone")
    func addNoteWhileTheSessionCloses() async throws {
        try await withWindow { window in
            window.beginStudying()
            window.cover.isPresented = false
            window.opener.request()
            try await Task.sleep(for: .milliseconds(200))
            #expect(window.opener.isRequested)
            #expect(window.editorsOpened == 0)

            window.cover.screenDisappeared(window.studyScreen)
            try await eventually("the editor open") { window.editorsOpened == 1 }
        }
    }

    @Test("A widget's link to a finished deck's options opens them over the session")
    func optionsDuringASession() async throws {
        try await withWindow { window in
            let store = try #require(window.app.store)
            let deck = try await store.addDeck(named: "Spanish")
            window.beginStudying()
            window.app.waitingDeckLink = .init(
                link: .deck(profileID: window.app.activeProfile.id, deckID: deck, action: .options)
            )

            await window.app.routeWaitingDeckLink()

            try await eventually("the options asked for") { window.cover.destination == .deckOptions(deckID: deck) }
            #expect(window.app.deckPresentation == nil)
        }
    }

    @Test("Add Note and a deck's options that wait for the same screen open one after the other, in the order they came", arguments: [true, false])
    func severalRequestsDuringASession(noteComesFirst: Bool) async throws {
        try await withWindow { window in
            let store = try #require(window.app.store)
            let deck = try await store.addDeck(named: "Spanish")
            window.beginStudying()
            // Such as the statistics, opened from the reviewer.
            window.cover.reviewerIsFree = false
            if noteComesFirst { window.opener.request() }
            window.app.waitingDeckLink = .init(
                link: .deck(profileID: window.app.activeProfile.id, deckID: deck, action: .options)
            )
            await window.app.routeWaitingDeckLink()
            if !noteComesFirst { window.opener.request() }
            try await Task.sleep(for: .milliseconds(200))
            #expect(window.cover.destination == nil)

            let screens: [ReviewerDestination] = [.addNote(homeDeckID: nil), .deckOptions(deckID: deck)]
            for screen in noteComesFirst ? screens : screens.reversed() {
                window.cover.reviewerIsFree = true
                try await eventually("the next screen asked for") { window.cover.destination != nil }
                // The other one leaves it be until the reviewer has shown it.
                try await Task.sleep(for: .milliseconds(200))
                #expect(window.cover.takeDestination() == screen)
                window.cover.reviewerIsFree = false
                try await Task.sleep(for: .milliseconds(200))
                #expect(window.cover.destination == nil)
            }
            #expect(!window.opener.isRequested)
            #expect(window.app.deckPresentation == nil)
            #expect(window.editorsOpened == 0)
        }
    }

    @Test("With a session in each of two windows side by side, a screen asked for opens in one of them", arguments: [false, true])
    func sessionsSideBySide(withANote: Bool) async throws {
        try await withWindow { window in
            let store = try #require(window.app.store)
            let deck = try await store.addDeck(named: "Spanish")
            let other = AppWindow(beside: window, phase: .active)
            let covers = [window.cover, other.cover]
            window.beginStudying()
            other.beginStudying()
            for cover in covers { cover.reviewerIsFree = false }
            window.app.waitingDeckLink = .init(
                link: .deck(profileID: window.app.activeProfile.id, deckID: deck, action: .options)
            )
            await window.app.routeWaitingDeckLink()
            if withANote { window.opener.request() }
            try await Task.sleep(for: .milliseconds(200))

            // Both windows can open it from the same moment on.
            for cover in covers { cover.reviewerIsFree = true }
            try await eventually("the options asked for") {
                covers.contains { $0.destination == .deckOptions(deckID: deck) }
            }
            try await Task.sleep(for: .milliseconds(200))
            let screens = covers.compactMap(\.destination)
            #expect(screens.filter { $0 == .deckOptions(deckID: deck) }.count == 1)
            #expect(screens.filter { $0 == .addNote(homeDeckID: nil) }.count == (withANote ? 1 : 0))
            #expect(window.app.deckPresentation == nil)
            #expect(!window.opener.isRequested)
            other.screen?.close()
        }
    }

    @Test("A link to a deck that no longer exists says so above the card")
    func missingDeckDuringASession() async throws {
        try await withWindow { window in
            window.beginStudying()
            window.app.waitingDeckLink = .init(
                link: .deck(profileID: window.app.activeProfile.id, deckID: 999, action: .study)
            )

            await window.app.routeWaitingDeckLink()

            try await eventually("the reviewer says so") {
                window.cover.notice == .problem("This Deck is no longer in your collection.")
            }
            #expect(window.app.deckLinkError == nil, "It is not said a second time after the session")
        }
    }

    @Test("A link that cannot open as a session closes says so once the session has gone")
    func missingDeckWhileTheSessionCloses() async throws {
        try await withWindow { window in
            window.beginStudying()
            window.cover.isPresented = false
            window.app.waitingDeckLink = .init(
                link: .deck(profileID: window.app.activeProfile.id, deckID: 999, action: .study)
            )
            await window.app.routeWaitingDeckLink()
            try await Task.sleep(for: .milliseconds(200))
            #expect(window.screen?.sheet == nil)

            window.endStudying()
            try await eventually("the alert") { window.screen?.sheet != nil }
        }
    }

    @Test("A file opened during a session is named above the card until the session closes, also when opened again")
    func importDuringASession() async throws {
        try await withWindow { window in
            window.beginStudying()
            await window.app.openPackage(FixturePackage.basicDeck.url)
            let notice = StudyCover.Notice.importWaits(fileNames: ["basic.apkg"])
            try await eventually("the file named") { window.cover.notice == notice }
            #expect(window.app.packageImport?.step == .idle)

            window.cover.notice = nil
            await window.app.openPackage(FixturePackage.basicDeck.url)
            try await eventually("the file named again") { window.cover.notice == notice }

            window.endStudying()
            await window.app.routeWaitingImport()
            #expect(window.app.packageImport?.step != .idle)
            window.app.packageImport?.cancel()
            #expect(!window.app.canRouteWaitingImport, "A file opened twice is imported once")
            try await eventually("nothing left to say") { window.cover.notice == nil }
        }
    }

    @Test("Of several files opened during a session, the one named first is the one that opens first", arguments: [
        [FixturePackage.basicDeck, .collection], [.collection, .basicDeck],
    ])
    func severalImportsDuringASession(files: [FixturePackage]) async throws {
        try await withWindow { window in
            window.beginStudying()
            for file in files { await window.app.openPackage(file.url) }
            try await eventually("the files named") {
                window.cover.notice == .importWaits(fileNames: files.map(\.fileName))
            }

            window.endStudying()
            for file in files {
                #expect(window.app.canRouteWaitingImport)
                await window.app.routeWaitingImport()
                #expect(window.app.fileToImport == file.fileName)
                window.app.packageImport?.cancel()
            }
        }
    }

    @Test("A session in another window does not hold up an import in this one")
    func importBesideASession() async throws {
        try await withWindow { window in
            let session = OpenScreen()
            session.open(in: try #require(window.app.store).openStudySessions)
            await window.app.openPackage(FixturePackage.basicDeck.url)
            try await eventually("the import goes on") {
                if case .choosingMergeOptions = window.app.packageImport?.step { true } else { false }
            }
        }
    }

    @Test("A window opened while a file waits for a session in another one goes on with the import")
    func importInANewWindow() async throws {
        try await withWindow { studying in
            studying.beginStudying()
            await studying.app.openPackage(FixturePackage.basicDeck.url)
            try await eventually("the file named") { studying.cover.notice == .importWaits(fileNames: ["basic.apkg"]) }

            studying.phase = .background
            let window = AppWindow(beside: studying, phase: .active)
            try await eventually("the import goes on") { window.app.fileToImport == "basic.apkg" }
            window.screen?.close()
        }
    }

    @Test("Side by side with a session, a link that cannot open is explained once, by the reviewer")
    func missingDeckSideBySide() async throws {
        try await withWindow { studying in
            studying.beginStudying()
            let window = AppWindow(beside: studying, phase: .active)
            window.app.waitingDeckLink = .init(
                link: .deck(profileID: window.app.activeProfile.id, deckID: 999, action: .study)
            )
            await window.app.routeWaitingDeckLink()
            try await eventually("the reviewer says so") {
                studying.cover.notice == .problem("This Deck is no longer in your collection.")
            }
            try await Task.sleep(for: .milliseconds(300))
            #expect(window.screen?.sheet == nil)
            #expect(window.app.deckLinkError == nil)
            window.screen?.close()
        }
    }

    @Test("A shared note that needs the editor waits for the session to close; one to add at once does not")
    func sharedNotesDuringASession() async throws {
        try await withWindow(phase: .background) { window in
            // A session in another window, which stays open, makes no difference.
            let other = AppWindow(beside: window)
            other.beginStudying()
            window.beginStudying()
            try await window.share([("editor", .fullEditor), ("quick", .quickAdd)])
            window.phase = .active

            let store = try #require(window.app.store)
            var added = 0
            for _ in 0..<250 where added == 0 {
                try await Task.sleep(for: .milliseconds(20))
                added = try await store.cardCount(matching: "deck:Phrases quick")
            }
            #expect(added == 1)
            try await Task.sleep(for: .milliseconds(200))
            #expect(window.app.appExtensions?.editorDraft == nil)

            window.endStudying()
            try await eventually("the editor open") { window.screen?.sheet != nil }
            #expect(window.app.appExtensions?.editorDraft?.draft.values.first == "editor")
            #expect(other.screen?.sheet == nil)
            other.screen?.close()
        }
    }

    /// Both windows take what was shared, in either order; the one in the
    /// session has to leave the note to the other.
    @Test("A shared note opens in a window without a session while another window has one", arguments: [true, false])
    func sharedNoteBesideASession(sessionComesFirst: Bool) async throws {
        try await withWindow(phase: .background) { window in
            let other = AppWindow(beside: window)
            other.beginStudying()
            try await window.share([("editor", .fullEditor)])
            for next in sessionComesFirst ? [other, window] : [window, other] {
                next.phase = .active
                try await Task.sleep(for: .milliseconds(1))
            }

            try await eventually("the editor open") { window.screen?.sheet != nil }
            #expect(other.screen?.sheet == nil)
            other.screen?.close()
        }
    }

    @Test("What is asked for goes to the window the learner is in, not to a session left open in another")
    func besideASessionLeftOpen() async throws {
        try await withWindow(phase: .background) { other in
            other.beginStudying()
            let window = AppWindow(beside: other, phase: .active)

            window.opener.request()
            try await eventually("the editor open") { window.editorsOpened == 1 }
            #expect(other.cover.destination == nil)

            window.app.waitingDeckLink = .init(
                link: .deck(profileID: window.app.activeProfile.id, deckID: 999, action: .study)
            )
            await window.app.routeWaitingDeckLink()
            try await eventually("the alert") { window.screen?.sheet != nil }
            #expect(window.app.deckLinkError != nil)
            #expect(other.cover.notice == nil)
            #expect(other.screen?.sheet == nil)

            // Back in the other window, the reviewer says it.
            other.phase = .active
            try await eventually("the reviewer says so") {
                other.cover.notice == .problem("This Deck is no longer in your collection.")
            }
            window.screen?.close()
        }
    }

    @Test("The study screen opens what it is asked for, and covers the window until it has gone")
    func studyScreen() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 1, toDeck: deck)
            let cover = StudyCover()
            cover.isPresented = true
            let screen = HostedScreen(StudyScreen(store: store, deck: StudyDeck(id: deck, name: "Spanish")).environment(cover))
            try await eventually("the reviewer ready") { cover.canOpen }

            cover.open(.statistics(deckID: deck))
            try await eventually("the screen opened") { cover.destination == nil && !cover.canOpen }

            cover.isPresented = false
            #expect(cover.isInPlace)
            screen.close()
            try await eventually("the study screen gone") { !cover.isInPlace }
        }
    }

    @Test("A session that has been dismissed no longer covers the window, even if its screen is never told")
    func dismissedSession() {
        let cover = StudyCover()
        cover.isPresented = true
        cover.screenAppeared(UUID())
        #expect(cover.isInPlace)
        cover.sessionClosed()
        #expect(!cover.isInPlace)
    }

    @Test("A session that replaces another covers the window all along, in whichever order the two screens change")
    func replacedSession() {
        let cover = StudyCover()
        let first = UUID(), second = UUID()
        cover.screenAppeared(first)
        cover.screenAppeared(second)
        cover.screenDisappeared(first)
        #expect(cover.isInPlace)
        cover.screenDisappeared(second)
        #expect(!cover.isInPlace)
    }

    /// Runs `body` with a window of an open app.
    private func withWindow(
        phase: ScenePhase = .active, _ body: @MainActor (AppWindow) async throws -> Void
    ) async throws {
        let folder = try TemporaryFolder()
        let location = CollectionLocation(folder: folder.url.appending(path: "Collection"))
        let backupFolder = folder.url.appending(path: "Backups")
        let bridge = ExtensionBridge(directory: folder.url.appending(path: "Extensions"))
        let app = AppModel(
            location: { location }, backupFolder: { backupFolder }, language: "en", extensionBridge: bridge
        )
        await app.open()
        let window = AppWindow(app: app, bridge: bridge, phase: phase)
        try await body(window)
        window.screen?.close()
        try await app.store?.close()
    }
}

/// The parts of a window that take what is asked for from outside the app.
@MainActor
@Observable
private final class AppWindow {
    let app: AppModel
    let opener: AddNoteOpener
    let cover = StudyCover()
    let studyScreen = UUID()
    var phase: ScenePhase
    private(set) var editorsOpened = 0
    private(set) var screen: HostedScreen?
    private let bridge: ExtensionBridge
    private let session = OpenScreen()

    init(app: AppModel, bridge: ExtensionBridge, opener: AddNoteOpener = AddNoteOpener(), phase: ScenePhase) {
        self.app = app
        self.bridge = bridge
        self.opener = opener
        self.phase = phase
        screen = app.store.map { HostedScreen(Content(window: self, store: $0)) }
    }

    /// Another window of the same app.
    convenience init(beside window: AppWindow, phase: ScenePhase = .background) {
        self.init(app: window.app, bridge: window.bridge, opener: window.opener, phase: phase)
    }

    private struct Content: View {
        unowned let window: AppWindow
        let store: CollectionStore

        var body: some View {
            Color.clear
                .modifier(OutsideRequests(model: window.app, cover: window.cover, addNoteOpener: window.opener))
                .modifier(ExtensionIntegration(store: store, profile: window.app.activeProfile, model: window.app))
                .environment(window.cover)
                .environment(\.addNote, AddNoteAction { [weak window] in window?.editorsOpened += 1 })
                .environment(\.scenePhase, window.phase)
        }
    }

    func beginStudying() {
        cover.isPresented = true
        cover.screenAppeared(studyScreen)
        cover.reviewerIsFree = true
        if let store = app.store { session.open(in: store.openStudySessions) }
    }

    func endStudying() {
        cover.isPresented = false
        cover.screenDisappeared(studyScreen)
        session.close()
    }

    /// Leaves notes for the app as the share extension does, for a deck named Phrases.
    func share(_ notes: [(front: String, mode: SharedNote.Mode)]) async throws {
        let store = try #require(app.store)
        let deck = try await store.addDeck(named: "Phrases")
        await app.appExtensions?.publish(store: store, profile: app.activeProfile, isCurrent: { true })
        let type = try #require(bridge.snapshot()?.noteTypes.first { $0.name == "Basic" })
        for note in notes {
            try bridge.enqueue(SharedNote(
                profileID: app.activeProfile.id, deckID: deck, noteTypeID: type.id, fieldNames: type.fields,
                values: [note.front, "back"], mode: note.mode
            ))
        }
    }
}
