import AppKit
@testable import AppShell
@testable import BrowseFeature
import CollectionStore
import CollectionTesting
import DeckOptionsFeature
import DecksFeature
import ExtensionBridge
import Foundation
@testable import NoteEditorFeature
import ReminderFeature
@testable import StudyFeature
import SwiftUI
import Testing

/// A widget link or reminder for another profile that arrives while the
/// learner is in the middle of something.
@MainActor
@Suite("Links to another profile", .timeLimit(.minutes(1)))
struct LinkToAnotherProfileTests {
    @Test("Leaving a study session for another profile ends the session, so its decks load")
    func duringAStudySession() async throws {
        try await withApp { app, french, _ in
            let session = OpenScreen()
            defer { session.close() }
            session.open(in: try #require(app.store).openStudySessions)
            #expect(app.isStudying)
            app.waitingDeckLink = .init(link: .decks(profileID: french.id))

            await app.routeWaitingDeckLink()

            #expect(app.activeProfile == french)
            #expect(app.decksRequested != nil)
            #expect(!app.isStudying)
        }
    }

    @Test("A link to a deck that no longer exists says so, in any profile", arguments: [DeckLink.Action.study, .options], [false, true])
    func missingDeck(action: DeckLink.Action, inOtherProfile: Bool) async throws {
        try await withApp { app, french, _ in
            let profile = inOtherProfile ? french : app.activeProfile
            app.waitingDeckLink = .init(link: .deck(profileID: profile.id, deckID: 999, action: action))

            await app.routeWaitingDeckLink()

            #expect(app.activeProfile == profile)
            #expect(app.deckLinkError == "This Deck is no longer in your collection.")
            #expect(app.deckPresentation == nil)
            #expect(app.waitingDeckLink == nil)
        }
    }

    @Test("A link that launches the app opens its deck, also a filtered one", arguments: ["Spanish", "Cram"])
    func fromAColdStart(name: String) async throws {
        try await withApp { app, french, _ in
            let store = try #require(app.store)
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.addBasicNotes(count: 1, toDeck: spanish)
            try await store.addFilteredDeck(named: "Cram", search: "deck:Spanish")
            let deck = try await store.deckID(named: name)
            let original = app.activeProfile
            // The app opens on French, as it was left.
            try await app.switchProfile(to: french.id)
            app.waitingDeckLink = .init(link: .deck(profileID: original.id, deckID: deck, action: .study))

            await app.routeWaitingDeckLink()

            #expect(app.deckLinkError == nil)
            #expect(app.deckPresentation?.deckID == deck)
            #expect(app.decksRequested != nil)
        }
    }

    @Test("A link waits while a screen with unsaved edits is open, and is followed once it closes", arguments: Editor.allCases)
    func whileEditing(in editor: Editor) async throws {
        try await withApp { app, french, _ in
            let original = app.activeProfile
            let store = try #require(app.store)
            let deck = try await store.addDeck(named: "Spanish")
            let card = try #require(try await store.addBasicNotes(count: 1, toDeck: deck).first)
            let note = try await store.core.getCard(.with { $0.cid = card }).noteID
            let noteType = try await store.core.getNote(.with { $0.nid = note }).notetypeID
            let screen = switch editor {
            case .note: HostedScreen(NoteEditorScreen(store: store))
            case .cardTemplates: HostedScreen(CardTemplateEditorScreen(store: store, noteTypeID: noteType, initialTemplate: 0))
            case .noteTypeChange: HostedScreen(ChangeNoteTypeScreen(store: store, noteIDs: [note]))
            case .deckOptions: HostedScreen(DeckOptionsScreen(store: store, deckID: deck))
            case .filteredDeck: HostedScreen(FilteredDeckScreen(store: store))
            case .customStudy: HostedScreen(CustomStudyScreen(store: store, deckID: deck) { _ in })
            case .findAndReplace: HostedScreen(BrowserActionSheet(prompt: .replace, model: CardBrowserModel(store: store)))
            case .tags: HostedScreen(ReviewerTagsSheet(model: StudySessionModel(store: store, deckID: deck), noteID: note))
            }
            try await eventually("the editor open") { store.isEditing }
            app.waitingDeckLink = .init(link: .decks(profileID: french.id))

            await app.routeWaitingDeckLink()
            #expect(app.activeProfile == original)
            #expect(app.waitingDeckLink != nil)
            #expect(app.deckLinkError == nil)

            screen.close()
            try await eventually("the editor closed") { !store.isEditing }
            await app.routeWaitingDeckLink()
            #expect(app.activeProfile == french)
            #expect(app.waitingDeckLink == nil)
        }
    }

    enum Editor: CaseIterable {
        case note, cardTemplates, noteTypeChange, deckOptions, filteredDeck, customStudy, findAndReplace, tags
    }

    @Test("An editor that shows a further screen of its own is still open")
    func editorWithAPushedScreen() async throws {
        try await withTemporaryCollection { store in
            let steps = EditorSteps()
            let screen = HostedScreen(EditorWithSteps(store: store, steps: steps))
            try await eventually("the editor open") { store.isEditing }

            steps.path = [1]
            try await eventually("the further screen shown") { steps.shown == 1 }
            #expect(store.isEditing)

            screen.close()
            try await eventually("the editor closed") { !store.isEditing }
        }
    }

    @Test("The reminders of the profile left behind count what was just studied", arguments: [true, false])
    func remindersAfterStudying(sessionIsOpen: Bool) async throws {
        let centre = PendingReminders()
        try await withApp(reminderCentre: centre) { app, french, preferences in
            let store = try #require(app.store)
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.makeDueToday(store.addBasicNotes(count: 3, toDeck: spanish))
            let reminder = ReminderModel(
                store: store, centre: centre, defaults: preferences, profileID: app.activeProfile.id
            )
            await reminder.setTime(Date.now.addingTimeInterval(3600))
            await reminder.setOn(true)
            #expect(centre.first?.body == "3 cards are due.")

            let session = OpenScreen()
            defer { session.close() }
            if sessionIsOpen { session.open(in: store.openStudySessions) }
            try await store.answerNextCard(inDeck: spanish, rating: .easy)
            try await app.switchProfile(to: french.id)

            #expect(centre.first?.body == "2 cards are due.")
        }
    }

    @Test("Once the switch has begun, a sync or export cannot start and cancel it")
    func nothingStartsDuringTheSwitch() async throws {
        let centre = PendingReminders()
        try await withApp(reminderCentre: centre) { app, french, _ in
            let store = try #require(app.store)
            app.waitingDeckLink = .init(link: .decks(profileID: french.id))
            // A sync asks the same before it starts, as the app returns to the foreground.
            centre.onRead = { if app.collectionIsIdle { _ = store.beginPackageExport() } }

            await app.routeWaitingDeckLink()

            #expect(app.activeProfile == french)
            #expect(app.deckLinkError == nil)
        }
    }

    @Test("What a background sync brought reaches the widgets and reminders at once, even during a session")
    func countsAfterABackgroundSync() async throws {
        let centre = PendingReminders()
        let folder = try TemporaryFolder()
        let bridge = ExtensionBridge(directory: folder.url)
        try await withApp(reminderCentre: centre, extensionBridge: bridge) { app, _, preferences in
            let store = try #require(app.store)
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.makeDueToday(store.addBasicNotes(count: 3, toDeck: spanish))
            let reminder = ReminderModel(
                store: store, centre: centre, defaults: preferences, profileID: app.activeProfile.id
            )
            await reminder.setTime(Date.now.addingTimeInterval(3600))
            await reminder.setOn(true)
            let session = OpenScreen()
            defer { session.close() }
            session.open(in: store.openStudySessions)
            try await store.answerNextCard(inDeck: spanish, rating: .easy)

            await app.updateWidgetsAndReminders()

            #expect(centre.first?.body == "2 cards are due.")
            #expect(bridge.snapshot()?.decks.first { $0.id == spanish }?.review == 2)
        }
    }

    /// Runs `body` with an open app that has a second profile, French.
    private func withApp(
        reminderCentre: (any NotificationCentre)? = nil,
        extensionBridge: ExtensionBridge? = nil,
        _ body: @MainActor (AppModel, CollectionProfile, UserDefaults) async throws -> Void
    ) async throws {
        let folder = try TemporaryFolder()
        let location = CollectionLocation(folder: folder.url.appending(path: "Collection"))
        let backupFolder = folder.url.appending(path: "Backups")
        let suite = "HayakiLinkTests.\(UUID())"
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let app = AppModel(
            location: { location }, backupFolder: { backupFolder }, language: "en", preferences: preferences,
            extensionBridge: extensionBridge, reminderCentre: reminderCentre
        )
        let french = try app.addProfile(named: "French")
        await app.open()
        try await body(app, french, preferences)
        try await app.store?.close()
    }
}

/// Keeps the pending reminders in memory, with notifications allowed.
@MainActor
private final class PendingReminders: NotificationCentre {
    private var pending: [String: ScheduledReminder] = [:]
    /// Runs each time a schedule looks at the pending reminders.
    var onRead: (() -> Void)?
    var first: ScheduledReminder? { pending.values.min { $0.delivery < $1.delivery } }

    func permission() async -> NotificationPermission { .allowed }
    func requestPermission() async throws -> Bool { true }
    func pendingReminders() async -> [ScheduledReminder] {
        onRead?()
        return pending.values.sorted { $0.delivery < $1.delivery }
    }

    func add(_ reminder: ScheduledReminder) async throws { pending[reminder.identifier] = reminder }
    func removeReminders(withIdentifiers identifiers: [String]) async {
        for identifier in identifiers { pending[identifier] = nil }
    }
}

/// A screen in a window outside every display: a sheet needs one that is open.
@MainActor
final class HostedScreen {
    private let window: NSWindow

    init(_ screen: some View) {
        _ = NSApplication.shared
        window = NSWindow(
            contentRect: NSRect(x: -9000, y: -9000, width: 400, height: 800), styleMask: .borderless, backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: screen)
        window.contentView?.layoutSubtreeIfNeeded()
        window.orderBack(nil)
    }

    /// The sheet or alert over the screen.
    var sheet: NSWindow? { window.attachedSheet }

    /// Closes the sheet with its keyboard shortcut, or with a `depth` of 2 the
    /// one over it. Returns whether it has one.
    func pressEscapeInSheet(depth: Int = 1) -> Bool {
        guard let sheet = depth == 2 ? sheet?.attachedSheet : sheet, let escape = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: sheet.windowNumber,
            context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53
        ) else { return false }
        return sheet.performKeyEquivalent(with: escape)
    }

    func close() {
        window.contentView = nil
        window.close()
    }
}

@MainActor
@Observable
private final class EditorSteps {
    var path: [Int] = []
    var shown: Int?
}

private struct EditorWithSteps: View {
    let store: CollectionStore
    @Bindable var steps: EditorSteps

    var body: some View {
        NavigationStack(path: $steps.path) {
            Text(verbatim: "Editor")
                .navigationDestination(for: Int.self) { step in
                    Text(verbatim: "Step").onAppear { steps.shown = step }
                }
        }
        .keepingCollectionOpen(store)
    }
}
