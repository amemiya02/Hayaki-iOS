import ExtensionBridge
import Foundation
import Testing

@Test("An extension saves a text draft for the profile it opened, even if the active profile changes")
func savingSharedText() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let bridge = ExtensionBridge(directory: directory)
    let original = UUID()
    let other = UUID()
    let draft = SharedNote(
        profileID: original, deckID: 47, noteTypeID: 102,
        fieldNames: ["Front", "Back"], values: ["one < two\n二", "answer"], mode: .quickAdd
    )

    try bridge.enqueue(draft)

    #expect(try bridge.pendingNotes(for: other).isEmpty)
    #expect(try bridge.pendingNotes(for: original) == [draft])
    try bridge.remove(draft)
    #expect(try bridge.pendingNotes(for: original).isEmpty)
}

@Test("An empty deck links to options and a deck with work links to the reviewer in its profile")
func widgetLinks() throws {
    let profile = UUID()
    let ready = ExtensionDeck(id: 146, name: "Spanish", isFiltered: false, new: 1, learning: 0, review: 0)
    let empty = ExtensionDeck(id: 159, name: "French", isFiltered: false, new: 0, learning: 0, review: 0)
    #expect(ready.destination == .study)
    #expect(empty.destination == .options)
    let readyLink = DeckLink.deck(profileID: profile, deckID: ready.id, action: .study)
    let emptyLink = DeckLink.deck(profileID: profile, deckID: empty.id, action: .options)
    #expect(DeckLink(url: readyLink.url) == readyLink)
    #expect(DeckLink(url: emptyLink.url) == emptyLink)
    #expect(DeckLink(url: try #require(URL(string: "hayaki://decks/\(profile)/146"))) == nil)
}

@Test("Widgets read the accent the app last published, in light and dark")
func sharingTheAccent() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let bridge = ExtensionBridge(directory: directory)
    #expect(bridge.accent() == nil)

    let accent = ExtensionAccent(lightRGB: 0xB04663, darkRGB: 0xFF9DB7)
    #expect(try bridge.publish(accent))
    #expect(ExtensionBridge(directory: directory).accent() == accent)
    // Publishing the same accent again changes nothing, so widgets need no reload.
    #expect(try bridge.publish(accent) == false)
}

@Test("A snapshot written before later days were stored still reads, and its counts stay until the app publishes again")
func readingAnOlderSnapshot() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = """
    {"profileID":"6F1C1B1E-0F0B-4B7B-9C53-0A5C4B0E8E11","profileName":"Italian","defaultDeckID":47,"defaultNoteTypeID":102,\
    "decks":[{"id":47,"name":"Phrases","isFiltered":false,"isVisibleInWidget":true,"new":3,"learning":0,"review":12}],\
    "noteTypes":[{"id":102,"name":"Basic","fields":["Front","Back"]}]}
    """
    try Data(file.utf8).write(to: directory.appending(path: "snapshot.json"))

    let snapshot = try #require(ExtensionBridge(directory: directory).snapshot())

    #expect(snapshot.noteTypes.first?.fields == ["Front", "Back"])
    #expect(snapshot.decks(at: .now) == [
        ExtensionDeck(id: 47, name: "Phrases", isFiltered: false, new: 3, learning: 0, review: 12),
    ])
    #expect(snapshot.dayStarts.isEmpty)
}

/// A learner who finished both decks today: French has cards again tomorrow,
/// Spanish the day after.
private let finishedToday = ExtensionSnapshot(
    profileID: UUID(), profileName: "Languages",
    decks: [
        ExtensionDeck(id: 146, name: "Spanish", isFiltered: false, new: 0, learning: 0, review: 0),
        ExtensionDeck(id: 159, name: "French", isFiltered: false, new: 0, learning: 0, review: 0),
    ],
    noteTypes: [], defaultDeckID: nil, defaultNoteTypeID: nil, nextDayAt: nextDay,
    laterDays: [
        [ExtensionDeckCounts(id: 159, new: 5, learning: 1, review: 60)],
        [ExtensionDeckCounts(id: 146, new: 0, learning: 0, review: 7), ExtensionDeckCounts(id: 159, new: 5, learning: 1, review: 72)],
    ]
)
private let nextDay = Date(timeIntervalSince1970: 1_798_657_200)
private let day: TimeInterval = 86_400

@Test("When a new study day starts, the widgets show its counts and open its decks for study")
func countsOfLaterDays() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    try ExtensionBridge(directory: directory).publish(finishedToday)
    let snapshot = try #require(ExtensionBridge(directory: directory).snapshot())
    #expect(snapshot == finishedToday)

    #expect(snapshot.decks(at: nextDay - 1) == snapshot.decks)
    #expect(snapshot.decks(at: nextDay - 1)?.map(\.destination) == [.options, .options])
    let tomorrow = try #require(snapshot.decks(at: nextDay))
    #expect(tomorrow.map(\.name) == ["Spanish", "French"])
    #expect(tomorrow.map(\.review) == [0, 60])
    #expect(tomorrow.map(\.destination) == [.options, .study])
    #expect(snapshot.decks(at: nextDay + day - 1) == tomorrow)
    #expect(snapshot.decks(at: nextDay + day)?.map(\.review) == [7, 72])

    // Nothing is known about the days after, so the widgets ask to open the app.
    #expect(snapshot.decks(at: nextDay + 2 * day) == nil)
    #expect(snapshot.dayStarts == [nextDay, nextDay + day, nextDay + 2 * day])
}

@Test("A publication that only counted today keeps the later days, without those that passed since")
func keepingLaterDays() {
    func countedToday(nextDayAt: Date, profileID: UUID = finishedToday.profileID) -> ExtensionSnapshot {
        var snapshot = ExtensionSnapshot(
            profileID: profileID, profileName: "Languages", decks: finishedToday.decks, noteTypes: [],
            defaultDeckID: nil, defaultNoteTypeID: nil, nextDayAt: nextDayAt
        )
        snapshot.keepLaterDays(of: finishedToday)
        return snapshot
    }

    #expect(countedToday(nextDayAt: nextDay) == finishedToday)
    // The clocks go forward an hour the next day.
    let nextMorning = countedToday(nextDayAt: nextDay + day - 3600)
    #expect(nextMorning.decks(at: nextDay + day)?.map(\.review) == [7, 72])
    #expect(nextMorning.decks(at: nextDay + 2 * day) == nil)
    // Days that are all over, or that a clock set back made meaningless.
    #expect(countedToday(nextDayAt: nextDay + 5 * day).decks(at: nextDay + 5 * day) == nil)
    #expect(countedToday(nextDayAt: nextDay - 5 * day).decks(at: nextDay - 5 * day) == nil)
    #expect(countedToday(nextDayAt: nextDay, profileID: UUID()).decks(at: nextDay) == nil)
}
