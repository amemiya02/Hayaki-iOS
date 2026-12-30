import AnkiCore
import AnkiProto
import CollectionStore
import ExtensionBridge
import Foundation
import NoteEditorFeature
import Observation
import StudyFeature
import SwiftUI
import WidgetKit

/// The app is the only process that uses the Anki core.
@MainActor
@Observable
final class AppExtensions {
    struct EditorDraft: Identifiable {
        let draft: SharedNote
        let editor: NoteEditorModel
        let destinationChanged: Bool
        let sceneID: UUID
        var id: UUID { draft.id }
    }

    private(set) var editorDraft: EditorDraft?
    private(set) var isConsuming = false
    @ObservationIgnored private let bridge: ExtensionBridge
    @ObservationIgnored private var noteTypeCache: (profileID: UUID, types: [ExtensionNoteType])?
    @ObservationIgnored private var noteTypeRevision = 0
    @ObservationIgnored private(set) var startedPublication = 0
    @ObservationIgnored private var completedPublication = 0
    /// The last publication started, while it reads the collection.
    @ObservationIgnored private var reading: Reading?

    private struct Reading {
        let store: CollectionStore
        let profile: CollectionProfile
        let revision: UInt64
        let includesLaterDays: Bool
        /// Whether it finished, rather than failed or was cancelled.
        let task: Task<Bool, Never>
    }

    init(bridge: ExtensionBridge) { self.bridge = bridge }

    /// Publishes the decks now and after every change that could alter them.
    /// Answers in a study session wait: whoever closes it publishes again. A
    /// sync, which changes everything, does not.
    func keepSnapshotCurrent(
        store: CollectionStore, profile: CollectionProfile,
        isStudying: @escaping () -> Bool, isCurrent: @escaping () -> Bool
    ) async {
        let changes = store.changes()
        await publish(store: store, profile: profile, includingLaterDays: false, isCurrent: isCurrent)
        var refresh: Task<Void, Never>?
        defer { refresh?.cancel() }
        for await event in changes where !event.isDisjoint(with: [.deck, .card, .notetype, .note, .config, .deckConfig, .studyQueues]) {
            if event.contains(.notetype) { invalidateNoteTypes() }
            let isSync = event == .everything
            guard isSync || !isStudying() else { continue }
            refresh?.cancel()
            refresh = Task {
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled, isSync || !isStudying() else { return }
                await publish(store: store, profile: profile, includingLaterDays: false, isCurrent: isCurrent)
            }
        }
    }

    /// Later days' counts take one more reading of every deck for each day.
    /// While the learner uses the app a publication leaves them as they are:
    /// another follows when a study session closes or the app is left.
    func publish(
        store: CollectionStore, profile: CollectionProfile, includingLaterDays: Bool = true,
        isCurrent: @escaping () -> Bool
    ) async {
        // Publications often start together, at launch above all. One reading
        // serves them all, unless the collection changes in the meantime.
        while let reading, reading.store === store, reading.profile == profile,
              reading.revision == store.changeRevision, reading.includesLaterDays || !includingLaterDays {
            if await reading.task.value, reading.revision == store.changeRevision { return }
        }
        guard isCurrent(), store.allowsNewProfileWork, !Task.isCancelled else { return }
        // This one may finish before an older one that also counts the later days, and then replaces it.
        let includingLaterDays = includingLaterDays || reading?.includesLaterDays == true
        startedPublication += 1
        let publication = startedPublication
        let task = Task {
            defer { if publication == startedPublication { reading = nil } }
            guard var snapshot = try? await readSnapshot(
                store: store, profile: profile, includingLaterDays: includingLaterDays
            ), isCurrent(), store.allowsNewProfileWork, !Task.isCancelled, publication > completedPublication
            else { return false }

            completedPublication = publication
            let stored = bridge.snapshot()
            if !includingLaterDays, let stored { snapshot.keepLaterDays(of: stored) }
            if snapshot != stored, (try? bridge.publish(snapshot)) != nil {
                reloadWidgets()
            }
            return true
        }
        reading = Reading(
            store: store, profile: profile, revision: store.changeRevision,
            includesLaterDays: includingLaterDays, task: task
        )
        await withTaskCancellationHandler { _ = await task.value } onCancel: { task.cancel() }
    }

    /// Widgets follow the selected theme's accent.
    func publish(_ accent: ExtensionAccent) {
        if (try? bridge.publish(accent)) == true { reloadWidgets() }
    }

    func clearSnapshot() {
        invalidateNoteTypes()
        try? bridge.clearSnapshot()
        reloadWidgets()
    }

    private func invalidateNoteTypes() {
        noteTypeRevision += 1
        noteTypeCache = nil
    }

    private func reloadWidgets() {
        #if os(iOS)
        WidgetCenter.shared.reloadTimelines(ofKind: ExtensionBridge.deckListWidgetKind)
        WidgetCenter.shared.reloadTimelines(ofKind: ExtensionBridge.singleDeckWidgetKind)
        #endif
    }

    /// How many days the widgets stay right without the app.
    private static let laterDayCount: Int64 = 7

    private func readSnapshot(
        store: CollectionStore, profile: CollectionProfile, includingLaterDays: Bool
    ) async throws -> ExtensionSnapshot {
        let normalDecks = try await store.core.getDeckNames(.with {
            $0.skipEmptyDefault = false
            $0.includeFiltered = false
        })
        let defaults = try await store.core.defaultsForAdding(.init())
        let types = try await noteTypes(in: store, profileID: profile.id)
        // Counting takes longest, so it comes last: at launch the deck list
        // asks for its own counts at the same time and need not wait for these.
        let nextDayAt = try await store.core.schedTimingToday().nextDayAt
        let root = try await store.core.deckTree(.with { $0.now = Int64(Date.now.timeIntervalSince1970) })
        var decks = Self.deckRows(root.children)
        // The tree can hide an empty Default deck that people may still add to.
        let ids = Set(decks.map(\.id))
        decks.append(contentsOf: normalDecks.entries.filter { !ids.contains($0.id) }.map {
            ExtensionDeck(id: $0.id, name: $0.name, isFiltered: false, new: 0, learning: 0, review: 0, isVisibleInWidget: false)
        })
        var laterDays: [[ExtensionDeckCounts]] = []
        // RWKV scheduling chooses the reviews of the current day only, so with
        // it the core gives today's review counts for every later day.
        if includingLaterDays, try await !store.rwkvStatus().enabled {
            for day in 0..<Self.laterDayCount {
                try Task.checkCancellation()
                let root = try await store.core.deckTree(.with { $0.now = nextDayAt + day * 86_400 })
                laterDays.append(Self.deckRows(root.children).filter { $0.destination == .study }.map {
                    ExtensionDeckCounts(id: $0.id, new: $0.new, learning: $0.learning, review: $0.review)
                })
            }
        }
        return ExtensionSnapshot(
            profileID: profile.id, profileName: profile.name, decks: decks, noteTypes: types,
            defaultDeckID: defaults.deckID, defaultNoteTypeID: defaults.notetypeID,
            nextDayAt: Date(timeIntervalSince1970: TimeInterval(nextDayAt)), laterDays: laterDays
        )
    }

    private func noteTypes(in store: CollectionStore, profileID: UUID) async throws -> [ExtensionNoteType] {
        if let noteTypeCache, noteTypeCache.profileID == profileID { return noteTypeCache.types }
        let revision = noteTypeRevision
        let names = try await store.core.getNotetypeNames()
        var noteTypes: [ExtensionNoteType] = []
        for name in names.entries {
            try Task.checkCancellation()
            let type = try await store.core.getNotetype(.with { $0.ntid = name.id })
            if type.config.originalStockKind != .imageOcclusion, !type.fields.isEmpty {
                noteTypes.append(ExtensionNoteType(id: type.id, name: type.name, fields: type.fields.map(\.name)))
            }
        }
        if revision == noteTypeRevision { noteTypeCache = (profileID, noteTypes) }
        return noteTypes
    }

    private static func deckRows(_ nodes: [Anki_Decks_DeckTreeNode], parent: String? = nil) -> [ExtensionDeck] {
        nodes.flatMap { deck in
            let name = parent.map { "\($0)::\(deck.name)" } ?? deck.name
            let row = ExtensionDeck(id: deck.deckID, name: name, isFiltered: deck.filtered,
                                    new: Int(deck.newCount), learning: Int(deck.learnCount), review: Int(deck.reviewCount),
                                    isVisibleInWidget: deck.deckID != 1 || deck.totalIncludingChildren > 0)
            return [row] + deckRows(deck.children, parent: name)
        }
    }

    /// Quick Add uses the same validation and collection operation as Add Note.
    /// If the destination changed or needs confirmation, hand the text to the editor.
    /// - Parameter isCovered: Whether a study session covers the window, whose
    ///   editor would not show. What needs it stays for later, or another window.
    func consumeNotes(
        profileID: UUID, store: CollectionStore, sceneID: UUID, isCovered: () -> Bool = { false }
    ) async {
        guard !isConsuming, editorDraft == nil, store.allowsNewProfileWork else { return }
        guard let pending = try? bridge.pendingNotes(for: profileID), !pending.isEmpty else { return }
        isConsuming = true
        defer { isConsuming = false }

        for var draft in pending {
            guard store.allowsNewProfileWork, !Task.isCancelled else { return }
            let editor = NoteEditorModel(store: store)
            await editor.load()
            guard editor.state == .ready, !Task.isCancelled else { return }
            let deckExists = editor.decks.contains { $0.id == draft.deckID }
            let typeExists = editor.notetypes.contains { $0.id == draft.noteTypeID }
            if typeExists {
                do { try await editor.selectNotetype(draft.noteTypeID) } catch { return }
            }
            guard !Task.isCancelled else { return }
            if deckExists { editor.selectDeck(draft.deckID) }
            let fieldsMatch = editor.fields.map(\.name) == draft.fieldNames && editor.fields.count == draft.values.count
            if fieldsMatch {
                for (index, value) in draft.values.enumerated() { editor.setText(value, ofField: index) }
            } else {
                // Preserve the shared text even if a sync or import changed the field layout.
                editor.setText(draft.values.filter { !$0.isEmpty }.joined(separator: "\n\n"), ofField: 0)
            }

            let destinationChanged = !deckExists || !typeExists || !fieldsMatch
            if draft.mode == .quickAdd && !destinationChanged {
                // If the app stops after calling the core, review the draft before retrying.
                draft.mode = .fullEditor
                guard (try? bridge.enqueue(draft)) != nil else { return }
                if case .added = await editor.add() {
                    try? bridge.remove(draft)
                    continue
                }
            }
            guard !isCovered() else { continue }
            editorDraft = EditorDraft(
                draft: draft, editor: editor, destinationChanged: destinationChanged, sceneID: sceneID
            )
            return
        }
    }

    func dismissDraft(_ draft: EditorDraft) {
        guard editorDraft?.id == draft.id else { return }
        try? bridge.remove(draft.draft)
        editorDraft = nil
    }

    func releaseDraft(in sceneID: UUID) {
        if editorDraft?.sceneID == sceneID { editorDraft = nil }
    }
}

struct ExtensionIntegration: ViewModifier {
    let store: CollectionStore
    let profile: CollectionProfile
    let model: AppModel
    @Environment(StudyCover.self) private var cover: StudyCover?
    @Environment(\.scenePhase) private var scenePhase
    @State private var sceneID = UUID()

    func body(content: Content) -> some View {
        content
            .task(id: profile) {
                await model.appExtensions?.keepSnapshotCurrent(
                    store: store, profile: profile, isStudying: { model.isStudying }, isCurrent: isCurrent
                )
            }
            .task(id: scenePhase) {
                guard (scenePhase == .active || scenePhase == .background), isCurrent() else { return }
                if scenePhase == .background || !model.isStudying {
                    await model.appExtensions?.publish(
                        store: store, profile: profile, includingLaterDays: scenePhase == .background, isCurrent: isCurrent
                    )
                }
                if scenePhase == .active { await consume() }
            }
            .onChange(of: model.isStudying) { _, studying in
                guard !studying else { return }
                Task {
                    // The deck list, back on the screen, reads its counts first.
                    try? await Task.sleep(for: .milliseconds(400))
                    guard !model.isStudying else { return }
                    await model.appExtensions?.publish(store: store, profile: profile, isCurrent: isCurrent)
                }
            }
            .onChange(of: isCovered) { _, covered in
                if !covered && scenePhase == .active { Task { await consume() } }
            }
            .onChange(of: store.isEditing) { _, editing in
                if !editing && scenePhase == .active { Task { await consume() } }
            }
            .onChange(of: model.collectionIsIdle) { _, ready in
                if ready && scenePhase == .active { Task { await consume() } }
            }
            .onChange(of: model.waitingDeckLink) { _, link in
                if link == nil && scenePhase == .active { Task { await consume() } }
            }
            .onDisappear {
                model.appExtensions?.releaseDraft(in: sceneID)
            }
            .sheet(item: Binding(
                get: {
                    guard let draft = model.appExtensions?.editorDraft, draft.sceneID == sceneID else { return nil }
                    return draft
                },
                set: { (next: AppExtensions.EditorDraft?) in
                    guard next == nil, let service = model.appExtensions, let draft = service.editorDraft,
                          draft.sceneID == sceneID
                    else { return }
                    service.dismissDraft(draft)
                }
            ), onDismiss: {
                if scenePhase == .active { Task { await consume() } }
            }) { draft in
                NoteEditorScreen(sharedDraft: draft.editor)
                    .safeAreaInset(edge: .top, spacing: 0) {
                        if draft.destinationChanged {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Shared Note Destination Changed", bundle: .module).font(.headline)
                                Text("Review the deck, note type, and fields before adding this note.", bundle: .module)
                                    .font(.subheadline)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                            .background(.regularMaterial)
                        }
                    }
            }
    }

    private func isCurrent() -> Bool { model.activeProfile == profile && model.store === store }

    private var isCovered: Bool { cover?.isInPlace == true }

    private func consume() async {
        // Another window that is at it may leave a note which only this one can show.
        while model.appExtensions?.isConsuming == true, !Task.isCancelled {
            for await busy in Observations({ model.appExtensions?.isConsuming == true }) where !busy { break }
        }
        guard !Task.isCancelled, isCurrent(), model.canHandleExtensionWork, model.waitingDeckLink == nil else { return }
        await model.appExtensions?.consumeNotes(
            profileID: profile.id, store: store, sceneID: sceneID, isCovered: { isCovered }
        )
    }
}
