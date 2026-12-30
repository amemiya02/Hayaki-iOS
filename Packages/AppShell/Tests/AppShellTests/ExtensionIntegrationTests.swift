@testable import AppShell
@testable import CollectionStore
import CollectionTesting
import ExtensionBridge
import Foundation
import Synchronization
import Testing

@MainActor
@Test("A queued deck list or study destination opens another profile from a cold start", arguments: [1, nil] as [Int64?])
func coldDeckLink(deckID: Int64?) async throws {
    let folder = try TemporaryFolder()
    let location = CollectionLocation(folder: folder.url.appending(path: "Collection"))
    let backupFolder = folder.url.appending(path: "Backups")
    let suite = "HayakiExtensionTests.\(UUID())"
    let preferences = try #require(UserDefaults(suiteName: suite))
    defer { preferences.removePersistentDomain(forName: suite) }
    let app = AppModel(location: { location }, backupFolder: { backupFolder }, language: "en", preferences: preferences)
    let profile = try app.addProfile(named: "French")
    let link = deckID.map { DeckLink.deck(profileID: profile.id, deckID: $0, action: .study) }
        ?? .decks(profileID: profile.id)
    app.waitingDeckLink = .init(link: link)

    await app.routeWaitingDeckLink()
    #expect(app.waitingDeckLink != nil)
    await app.open()
    await app.routeWaitingDeckLink()

    #expect(app.activeProfile == profile)
    #expect(app.waitingDeckLink == nil)
    #expect(app.decksRequested != nil)
    #expect(app.deckPresentation?.deckID == deckID)
    if deckID != nil { #expect(app.deckPresentation?.showsOptions == false) }
    try await app.store?.close()
}

@MainActor
@Test("Shared plain text produces cards with escaped fields in the selected deck of the intended profile")
func sharedTextAddsNote() async throws {
    try await withTemporaryCollection { store in
        let folder = try TemporaryFolder()
        let bridge = ExtensionBridge(directory: folder.url)
        let service = AppExtensions(bridge: bridge)
        let profile = CollectionProfile(id: UUID(), name: "Italian")
        let deck = try await store.addDeck(named: "Phrases")
        await service.publish(store: store, profile: profile, isCurrent: { true })
        let snapshot = try #require(bridge.snapshot())
        let noteType = try #require(snapshot.noteTypes.first { $0.name == "Basic (type in the answer)" })
        let draft = SharedNote(
            profileID: profile.id, deckID: deck, noteTypeID: noteType.id, fieldNames: noteType.fields,
            values: ["one < two\n二", "answer"], mode: .quickAdd
        )
        try bridge.enqueue(draft)

        await service.consumeNotes(profileID: UUID(), store: store, sceneID: UUID())
        #expect(try await store.cardCount(matching: "deck:Phrases") == 0)
        await service.consumeNotes(profileID: profile.id, store: store, sceneID: UUID())
        #expect(service.editorDraft == nil)
        #expect(try bridge.pendingNotes(for: profile.id).isEmpty)
        let cid = try #require(try await store.core.searchCards(.with { $0.search = "deck:Phrases" }).ids.first)
        let card = try await store.core.getCard(.with { $0.cid = cid })
        let note = try await store.core.getNote(.with { $0.nid = card.noteID })
        #expect(card.deckID == deck)
        #expect(note.notetypeID == noteType.id)
        #expect(note.fields == ["one &lt; two<br>二", "answer"])
        await service.publish(store: store, profile: profile, isCurrent: { true })
        #expect(bridge.snapshot()?.decks.first(where: { $0.id == deck })?.new == 1)

        try await store.answerNextCard(inDeck: deck, rating: .easy)
        await service.publish(store: store, profile: profile, isCurrent: { true })
        #expect(bridge.snapshot()?.decks.first(where: { $0.id == deck })?.new == 0)
    }
}


@MainActor
@Test("A shared full-editor draft can be cancelled without adding a card")
func cancellingSharedDraft() async throws {
    try await withTemporaryCollection { store in
        let folder = try TemporaryFolder()
        let bridge = ExtensionBridge(directory: folder.url)
        let service = AppExtensions(bridge: bridge)
        let profile = CollectionProfile(id: UUID(), name: "Japanese")
        let deck = try await store.addDeck(named: "Phrases")
        await service.publish(store: store, profile: profile, isCurrent: { true })
        let snapshot = try #require(bridge.snapshot())
        let type = try #require(snapshot.noteTypes.first { $0.name == "Basic" })
        let draft = SharedNote(
            profileID: profile.id, deckID: deck, noteTypeID: type.id, fieldNames: type.fields,
            values: ["apples", "りんご"], mode: .fullEditor
        )
        try bridge.enqueue(draft)
        let scene = UUID()
        await service.consumeNotes(profileID: profile.id, store: store, sceneID: scene)

        let editorDraft = try #require(service.editorDraft)
        #expect(editorDraft.sceneID == scene)
        #expect(editorDraft.editor.fields.map(\.text) == ["apples", "りんご"])
        #expect(editorDraft.editor.deckID == deck)
        service.dismissDraft(editorDraft)
        #expect(try bridge.pendingNotes(for: profile.id).isEmpty)
        #expect(try await store.cardCount(matching: "deck:Phrases") == 0)
    }
}

@MainActor
@Test("The widgets' decks follow a change at once, but answers in a study session wait for whoever closes it")
func studyingDefersTheSnapshot() async throws {
    try await withTemporaryCollection { store in
        let folder = try TemporaryFolder()
        let bridge = ExtensionBridge(directory: folder.url)
        let service = AppExtensions(bridge: bridge)
        let profile = CollectionProfile(id: UUID(), name: "Italian")
        let deck = try await store.addDeck(named: "Phrases")
        try await store.addBasicNotes(count: 1, toDeck: deck)
        var isStudying = false
        func newCards() -> Int? { bridge.snapshot()?.decks.first { $0.id == deck }?.new }
        let app = Task {
            await service.keepSnapshotCurrent(
                store: store, profile: profile, isStudying: { isStudying }, isCurrent: { true }
            )
        }
        defer { app.cancel() }
        try await eventually("the decks published") { newCards() == 1 }
        try await store.addBasicNotes(count: 1, toDeck: deck)
        try await eventually("the added card published") { newCards() == 2 }

        isStudying = true
        try await store.answerNextCard(inDeck: deck, rating: .easy)
        try await Task.sleep(for: .seconds(1))
        #expect(newCards() == 2)

        // A sync brings more than the session's own answers.
        store.signal(.everything)
        try await eventually("the synced decks published") { newCards() == 1 }
    }
}

@MainActor
@Suite("Widget publications")
final class WidgetPublicationTests {
    private let folder: TemporaryFolder
    private let bridge: ExtensionBridge
    private let service: AppExtensions
    private let profile = CollectionProfile(id: UUID(), name: "Italian")

    init() throws {
        folder = try TemporaryFolder()
        bridge = ExtensionBridge(directory: folder.url)
        service = AppExtensions(bridge: bridge)
    }

    /// The deck as the widgets show it a number of study days from now.
    private func published(_ deck: Int64, in store: CollectionStore, daysAhead: Int = 0) async throws -> ExtensionDeck? {
        let nextDayAt = try await store.core.schedTimingToday().nextDayAt
        let date = daysAhead == 0 ? Date.now : Date(timeIntervalSince1970: TimeInterval(nextDayAt + Int64(daysAhead - 1) * 86_400))
        return bridge.snapshot()?.decks(at: date)?.first { $0.id == deck }
    }

    /// Runs `action` in the middle of the first reading of the collection:
    /// today's cards are counted and the later days' are not.
    private func duringTheReading(of store: CollectionStore, _ action: @escaping @Sendable (CollectionStore) async throws -> Void) {
        let isFirst = Mutex(true)
        store.rwkvPreparation.status = { [weak store] _ in
            if isFirst.withLock({ first in defer { first = false }; return first }), let store {
                try? await action(store)
            }
            return .init()
        }
    }

    @Test("After a finished day, the widgets already have the cards of the days that follow")
    func laterDays() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Phrases")
            try await store.makeDue(inDays: 1, store.addBasicNotes(count: 1, toDeck: deck))
            try await store.makeDue(inDays: 3, store.addBasicNotes(count: 2, toDeck: deck))

            await service.publish(store: store, profile: profile, isCurrent: { true })

            let today = try #require(try await published(deck, in: store))
            #expect(today.review == 0)
            #expect(today.destination == .options)
            let tomorrow = try #require(try await published(deck, in: store, daysAhead: 1))
            #expect(tomorrow.review == 1)
            #expect(tomorrow.destination == .study)
            #expect(try await published(deck, in: store, daysAhead: 2)?.review == 1)
            #expect(try await published(deck, in: store, daysAhead: 3)?.review == 3)
            #expect(try await published(deck, in: store, daysAhead: 7)?.review == 3)
            #expect(try await published(deck, in: store, daysAhead: 8) == nil)
        }
    }

    @Test("A publication while the learner uses the app counts today only and keeps the later days")
    func todayOnly() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Phrases")
            try await store.makeDue(inDays: 1, store.addBasicNotes(count: 1, toDeck: deck))
            await service.publish(store: store, profile: profile, includingLaterDays: false, isCurrent: { true })
            #expect(try await published(deck, in: store)?.review == 0)
            #expect(try await published(deck, in: store, daysAhead: 1) == nil)

            await service.publish(store: store, profile: profile, isCurrent: { true })
            try await store.addBasicNotes(count: 1, toDeck: deck)
            await service.publish(store: store, profile: profile, includingLaterDays: false, isCurrent: { true })

            #expect(try await published(deck, in: store)?.new == 1)
            #expect(try await published(deck, in: store, daysAhead: 1)?.review == 1)
        }
    }

    @Test("With RWKV scheduling, which only knows today's reviews, the widgets ask to open the app the next day")
    func rwkvScheduling() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Phrases")
            try await store.makeDue(inDays: 1, store.addBasicNotes(count: 1, toDeck: deck))
            try await store.modify(.setConfigJson(.with {
                $0.key = RwkvScheduling.configKey
                $0.valueJson = Data("true".utf8)
            }))

            await service.publish(store: store, profile: profile, isCurrent: { true })

            #expect(try await published(deck, in: store)?.review == 0)
            #expect(try await published(deck, in: store, daysAhead: 1) == nil)
        }
    }

    @Test("Publications that start together read an unchanged collection once")
    func sharedReading() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Phrases")
            try await store.addBasicNotes(count: 1, toDeck: deck)

            async let first: Void = service.publish(store: store, profile: profile, isCurrent: { true })
            async let second: Void = service.publish(store: store, profile: profile, isCurrent: { true })
            _ = await (first, second)

            #expect(service.startedPublication == 1)
            #expect(try await published(deck, in: store)?.new == 1)

            // Time alone changes the counts, so a later publication reads again.
            await service.publish(store: store, profile: profile, isCurrent: { true })
            #expect(service.startedPublication == 2)
        }
    }

    @Test("A change while the collection is being read for two publications reaches the widgets")
    func changeDuringTheReading() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Phrases")
            try await store.addBasicNotes(count: 1, toDeck: deck)
            duringTheReading(of: store) { try await $0.addBasicNotes(count: 1, toDeck: deck) }

            async let first: Void = service.publish(store: store, profile: profile, isCurrent: { true })
            async let second: Void = service.publish(store: store, profile: profile, isCurrent: { true })
            _ = await (first, second)

            #expect(try await published(deck, in: store)?.new == 2)
        }
    }

    @Test("A publication that overtakes one with later days counts those too")
    func overtakingTheLaterDays() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Phrases")
            let cards = try await store.addBasicNotes(count: 1, toDeck: deck)
            duringTheReading(of: store) { [service, profile] store in
                try await store.makeDue(inDays: 1, cards)
                await service.publish(store: store, profile: profile, includingLaterDays: false, isCurrent: { true })
            }

            await service.publish(store: store, profile: profile, isCurrent: { true })

            #expect(service.startedPublication == 2)
            #expect(try await published(deck, in: store)?.new == 0)
            #expect(try await published(deck, in: store, daysAhead: 1)?.review == 1)
        }
    }

    @Test("A cancelled publication does not take the one that shares its reading with it")
    func cancelledReading() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Phrases")
            try await store.addBasicNotes(count: 1, toDeck: deck)

            let first = Task { await service.publish(store: store, profile: profile, isCurrent: { true }) }
            while service.startedPublication == 0 { await Task.yield() }
            let second = Task { await service.publish(store: store, profile: profile, isCurrent: { true }) }
            await Task.yield()
            first.cancel()
            await first.value
            await second.value

            #expect(try await published(deck, in: store)?.new == 1)
        }
    }
}
