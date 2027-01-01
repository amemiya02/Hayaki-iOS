import AppKit
@testable import AppShell
import CollectionStore
import CollectionTesting
import DecksFeature
import ExtensionBridge
import Foundation
import Testing

/// The app's whole window, with the study screen over it.
@MainActor
@Suite("The window during a study session", .serialized, .timeLimit(.minutes(1)))
struct StudyingWindowTests {
    @Test("Closing the session, as Import Now does, opens the first of the files that wait", arguments: [
        [FixturePackage.basicDeck, .collection], [.collection, .basicDeck],
    ])
    func filesOpenedDuringTheSession(files: [FixturePackage]) async throws {
        try await withSession { app, screen, _ in
            for file in files { await app.openPackage(file.url) }
            #expect(app.importsWaitingForStudy.map(\.fileName) == files.map(\.fileName))
            #expect(app.packageImport?.step == .idle)

            #expect(screen.pressEscapeInSheet())

            try await eventually("the session closed") { !app.isStudying }
            #expect(screen.sheet == nil, "An import sheet can show now")
            await app.routeWaitingImport()
            try await eventually("an import's first question") { app.fileToImport != nil }
            #expect(app.fileToImport == files[0].fileName)
        }
    }

    @Test("A widget's link opens a deck's options over the session, not behind it")
    func options() async throws {
        try await withSession { app, screen, deck in
            app.waitingDeckLink = .init(link: .deck(profileID: app.activeProfile.id, deckID: deck, action: .options))
            await app.routeWaitingDeckLink()
            try await eventually("the options over the session") { screen.sheet?.attachedSheet != nil }
            #expect(app.deckPresentation == nil)
            #expect(app.isStudying)
        }
    }

    @Test("Side by side with a window that shows the deck list, a widget's link opens a deck's options in one of the two")
    func optionsBesideTheDeckList() async throws {
        try await withSession { app, screen, deck in
            let other = try Self.window(of: app)
            defer { other.close() }
            // The deck list opens a deck's options only once it has loaded.
            try await Task.sleep(for: .milliseconds(600))
            var options: [NSWindow] { [screen.sheet?.attachedSheet, other.sheet].compactMap(\.self) }

            app.waitingDeckLink = .init(link: .deck(profileID: app.activeProfile.id, deckID: deck, action: .options))
            await app.routeWaitingDeckLink()
            try await eventually("the options") { !options.isEmpty }
            try await Task.sleep(for: .milliseconds(600))
            #expect(options.count == 1)
            #expect(app.deckPresentation == nil)
        }
    }

    @Test("Add Note asked for while a deck's options are open over the session opens after them, still over it")
    func addNoteAfterOptions() async throws {
        try await withSession { app, screen, deck in
            app.waitingDeckLink = .init(link: .deck(profileID: app.activeProfile.id, deckID: deck, action: .options))
            await app.routeWaitingDeckLink()
            try await eventually("the options over the session") { screen.sheet?.attachedSheet != nil }

            // The window takes the requests of the whole app.
            defer { _ = AddNoteOpener.shared.takeRequest() }
            AddNoteOpener.shared.request()
            try await Task.sleep(for: .milliseconds(300))
            #expect(AddNoteOpener.shared.isRequested, "It waits, and is not lost")

            #expect(screen.pressEscapeInSheet(depth: 2))
            try await eventually("the reviewer free again") { !AddNoteOpener.shared.isRequested }
            // By now the options have gone, so what is there is the editor.
            try await Task.sleep(for: .milliseconds(1000))
            #expect(screen.sheet?.attachedSheet != nil)
            #expect(app.store?.isEditing == true)
            #expect(app.isStudying)
        }
    }

    @Test("A deck that replaces the one studied keeps the session open, and closing it ends the session")
    func replacedSession() async throws {
        try await withSession { app, screen, _ in
            let store = try #require(app.store)
            let other = try await store.addDeck(named: "Italian")
            try await store.addBasicNotes(count: 1, toDeck: other)
            await app.openPackage(FixturePackage.basicDeck.url)

            app.waitingDeckLink = .init(link: .deck(profileID: app.activeProfile.id, deckID: other, action: .study))
            await app.routeWaitingDeckLink()
            for _ in 0..<75 {
                try await Task.sleep(for: .milliseconds(20))
                #expect(app.isStudying)
            }
            #expect(app.packageImport?.step == .idle)

            #expect(screen.pressEscapeInSheet())
            try await eventually("the session closed") { !app.isStudying }
            await app.routeWaitingImport()
            try await eventually("the import's first question") { app.fileToImport == "basic.apkg" }
        }
    }

    @Test("A shared note that needs the editor opens in it once the session has closed")
    func sharedNote() async throws {
        let extensions = try TemporaryFolder()
        let bridge = ExtensionBridge(directory: extensions.url)
        try await withSession(extensionBridge: bridge) { app, screen, deck in
            try bridge.enqueue(SharedNote(
                profileID: app.activeProfile.id, deckID: deck, noteTypeID: 0, fieldNames: [], values: ["tener"], mode: .fullEditor
            ))
            // The app looks for shared notes whenever an editor closes.
            let editor = OpenScreen()
            editor.open(in: try #require(app.store).openEditors)
            try await Task.sleep(for: .milliseconds(100))
            editor.close()
            try await Task.sleep(for: .milliseconds(500))
            #expect(app.appExtensions?.editorDraft == nil)

            #expect(screen.pressEscapeInSheet())
            try await eventually("the editor open") { app.appExtensions?.editorDraft != nil && screen.sheet != nil }
            #expect(!app.isStudying)
        }
    }

    /// Runs `body` with a window in which a deck is being studied.
    private func withSession(
        extensionBridge: ExtensionBridge? = nil,
        _ body: @MainActor (AppModel, HostedScreen, _ deck: Int64) async throws -> Void
    ) async throws {
        let folder = try TemporaryFolder()
        let location = CollectionLocation(folder: folder.url.appending(path: "Collection"))
        let backupFolder = folder.url.appending(path: "Backups")
        let app = AppModel(
            location: { location }, backupFolder: { backupFolder }, language: "en", extensionBridge: extensionBridge
        )
        await app.open()
        let store = try #require(app.store)
        let deck = try await store.addDeck(named: "Spanish")
        try await store.addBasicNotes(count: 1, toDeck: deck)
        let screen = try Self.window(of: app)
        app.deckPresentation = DeckPresentation(deckID: deck, showsOptions: false)
        try await eventually("the session open") { app.isStudying && screen.sheet != nil }
        try await body(app, screen, deck)
        screen.close()
        try await store.close()
    }

    /// A window the learner is in.
    private static func window(of app: AppModel) throws -> HostedScreen {
        let store = try #require(app.store), sync = try #require(app.sync), backups = try #require(app.backups)
        return HostedScreen(
            SectionsView(store: store, sync: sync, backups: backups, model: app).environment(\.scenePhase, .active)
        )
    }
}

extension AppModel {
    /// The file whose import has gone on to its first question.
    var fileToImport: String? {
        switch packageImport?.step {
        case .confirmingReplace(let package), .choosingMergeOptions(let package): package.name
        default: nil
        }
    }
}
