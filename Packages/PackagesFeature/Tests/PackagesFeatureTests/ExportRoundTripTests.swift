import AnkiCore
import AnkiProto
import CollectionStore
import CollectionTesting
import Foundation
import PackagesFeature
import Testing

/// Every export is checked the way it will be used: the file the core wrote is
/// imported into a fresh collection through the core, and that collection
/// must hold the same notes, cards, scheduling, review history and media.
@MainActor
@Suite("Exporting packages: round trips through a fresh collection", .timeLimit(.minutes(3)))
struct ExportRoundTripTests {
    @Test("A collection package carries the whole collection: notes, cards, scheduling, review history and media")
    func collectionPackage() async throws {
        try await withTemporaryCollection { store in
            try await store.importFixture(.collection)
            let original = try await store.snapshot()
            let originalMedia = try store.mediaContents()
            #expect(original.notes.count == 8)
            #expect(original.reviewCount == 4)
            let exports = try TemporaryFolder()
            let model = PackageExportModel(store: store, exportFolder: exports.url)

            await model.export()

            let package = try #require(model.exportedPackage, "expected a finished export, got \(model.step)")
            #expect(package.kind == .collectionPackage)
            #expect(package.url.deletingLastPathComponent().standardizedFileURL == exports.url.standardizedFileURL)
            #expect(package.url.pathExtension == "colpkg")
            // The collection is open again afterwards and unchanged.
            let afterwards = try await store.snapshot()
            #expect(afterwards.differences(from: original) == [])

            try await withTemporaryCollection { fresh in
                try await fresh.importPackage(at: package.url)
                #expect(try await fresh.contents() == FixturePackage.collection.contents)
                let imported = try await fresh.snapshot()
                #expect(imported.differences(from: original) == [])
                #expect(try fresh.mediaContents() == originalMedia)
            }
        }
    }

    @Test("A deck package carries its deck and subdecks with their notes, cards, scheduling, review history and media")
    func deckPackage() async throws {
        try await withTemporaryCollection { store in
            try await store.importFixture(.collection)
            let spanish = try await store.deckID(named: "Languages::Spanish")
            let original = try await store.snapshot(matching: "deck:Languages::Spanish")
            let originalMedia = try store.mediaContents()
            #expect(original.notes.count == 4)
            #expect(original.reviewCount == 2)
            let exports = try TemporaryFolder()
            let model = PackageExportModel(store: store, exportFolder: exports.url, decks: [spanish])
            model.options.includeScheduling = true

            await model.export()

            let package = try #require(model.exportedPackage, "expected a finished export, got \(model.step)")
            #expect(package.kind == .deckPackage)
            #expect(package.name == "Languages__Spanish.apkg")
            #expect(package.noteCount == 4)
            try await withTemporaryCollection { fresh in
                try await fresh.importPackage(at: package.url)
                #expect(try await fresh.contents() == FixturePackage.basicDeck.contents)
                let imported = try await fresh.snapshot()
                #expect(imported.differences(from: original) == [])
                #expect(try fresh.mediaContents() == originalMedia)
            }
        }
    }

    /// The file's name is decomposed, so が, 각 and ᾧ take more bytes in it than in the deck's name.
    @Test("A deck whose full name is too long for a file exports under its own name, cut to fit, and its id", arguments: [
        String(repeating: "語", count: 100), String(repeating: "が", count: 100), String(repeating: "각", count: 100),
        String(repeating: "\u{1FA7}", count: 80),
        String(repeating: "👩‍👩‍👧‍👦", count: 20), "N1 " + String(repeating: "vocabulary ", count: 30),
    ])
    func longDeckName(name: String) async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "日本語::JLPT::\(name)")
            try await store.addBasicNotes(count: 1, toDeck: deck)
            let exports = try TemporaryFolder()
            let model = PackageExportModel(store: store, exportFolder: exports.url, decks: [deck])

            await model.export()

            let package = try #require(model.exportedPackage, "expected a finished export, got \(model.step)")
            try #require(package.name.hasSuffix("-\(deck).apkg"))
            let stem = package.name.dropLast("-\(deck).apkg".count)
            #expect(!stem.isEmpty)
            #expect(package.name.utf8.count <= 255)
            #expect(name.hasPrefix(stem), "It begins with the deck's own name and ends between two characters: \(package.name)")
            #expect(try FileManager.default.contentsOfDirectory(atPath: exports.url.path).count == 1)
        }
    }

    @Test("A parent's name stays in the file name while there is room for it")
    func longParentName() async throws {
        try await withTemporaryCollection { store in
            let parent = String(repeating: "語", count: 70)
            let deck = try await store.addDeck(named: "\(parent)::N1::語彙")
            try await store.addBasicNotes(count: 1, toDeck: deck)
            let exports = try TemporaryFolder()
            let model = PackageExportModel(store: store, exportFolder: exports.url, decks: [deck])

            await model.export()
            #expect(model.exportedPackage?.name == "\(parent)__N1__語彙.apkg")

            let deeper = try await store.addDeck(named: "\(parent)::N1::語彙::\(parent.prefix(50))")
            try await store.addBasicNotes(count: 1, toDeck: deeper)
            model.selectedDeckIDs = [deeper]
            await model.export()
            #expect(model.exportedPackage?.name == "N1__語彙__\(parent.prefix(50))-\(deeper).apkg")
        }
    }

    @Test("Decks whose shortened names begin alike do not replace each other's files")
    func alikeLongNames() async throws {
        try await withTemporaryCollection { store in
            let course = "日本語能力試験対策コース::" + String(repeating: "語彙と文法のまとめ・", count: 8)
            let exports = try TemporaryFolder()
            var written: [(url: URL, notes: Int)] = []
            for (index, name) in ["第1課", "\(course)上巻::第1課", "\(course)下巻::第1課"].enumerated() {
                let deck = try await store.addDeck(named: name)
                try await store.addBasicNotes(count: index + 1, toDeck: deck)
                let model = PackageExportModel(store: store, exportFolder: exports.url, decks: [deck])
                await model.export()
                let package = try #require(model.exportedPackage, "expected a finished export, got \(model.step)")
                written.append((package.url, index + 1))

                // The same deck again takes the place of its earlier file, as with a name that fits.
                await model.export()
                #expect(model.exportedPackage?.url == package.url)
            }

            #expect(try FileManager.default.contentsOfDirectory(atPath: exports.url.path).count == 3)
            for (url, notes) in written {
                try await withTemporaryCollection { fresh in
                    try await fresh.importPackage(at: url)
                    #expect(try await fresh.contents().notes == notes, "\(url.lastPathComponent)")
                }
            }
        }
    }

    @Test("Several chosen decks go into one deck package")
    func severalDecks() async throws {
        try await withTemporaryCollection { store in
            try await store.importFixture(.collection)
            let chosen: Set = [
                try await store.deckID(named: "Languages::Spanish"),
                try await store.deckID(named: "Geography"),
            ]
            let original = try await store.snapshot(matching: "deck:Languages::Spanish OR deck:Geography")
            #expect(original.notes.count == 6)
            let exports = try TemporaryFolder()
            let model = PackageExportModel(
                store: store, exportFolder: exports.url, decks: chosen,
                now: { Date(timeIntervalSince1970: 1_800_000_000) }
            )
            model.options.includeScheduling = true

            await model.export()

            let package = try #require(model.exportedPackage, "expected a finished export, got \(model.step)")
            #expect(package.noteCount == 6)
            #expect(package.name.hasPrefix("decks-2027-01-1"))
            #expect(package.name.hasSuffix(".apkg"))
            try await withTemporaryCollection { fresh in
                try await fresh.importPackage(at: package.url)
                #expect(try await fresh.deckNames() == ["Default", "Geography", "Languages", "Languages::Spanish"])
                let imported = try await fresh.snapshot()
                #expect(imported.differences(from: original) == [])
            }
        }
    }

    @Test("Without scheduling, a deck package's cards arrive as new cards with no review history")
    func withoutScheduling() async throws {
        try await withTemporaryCollection { store in
            try await store.importFixture(.collection)
            let spanish = try await store.deckID(named: "Languages::Spanish")
            let original = try await store.snapshot(matching: "deck:Languages::Spanish")
            let exports = try TemporaryFolder()
            // Starting from a deck, scheduling is off, as in desktop Anki.
            let model = PackageExportModel(store: store, exportFolder: exports.url, decks: [spanish])
            #expect(model.options.includeScheduling == false)

            await model.export()

            let package = try #require(model.exportedPackage, "expected a finished export, got \(model.step)")
            try await withTemporaryCollection { fresh in
                try await fresh.importPackage(at: package.url)
                let imported = try await fresh.snapshot()
                #expect(imported.notes.map(\.guid) == original.notes.map(\.guid))
                #expect(imported.notes.map(\.fields) == original.notes.map(\.fields))
                #expect(imported.reviewCount == 0)
                #expect(try await fresh.contents().studiedCards == 0)
            }
        }
    }

    @Test("Without media, the package holds no media files")
    func withoutMedia() async throws {
        for kind in [PackageKind.collectionPackage, .deckPackage] {
            try await withTemporaryCollection { store in
                try await store.importFixture(.collection)
                let spanish = try await store.deckID(named: "Languages::Spanish")
                let exports = try TemporaryFolder()
                let model = PackageExportModel(store: store, exportFolder: exports.url, decks: [spanish])
                model.kind = kind
                model.options.includeMedia = false

                await model.export()

                let package = try #require(model.exportedPackage, "expected a finished export, got \(model.step)")
                try await withTemporaryCollection { fresh in
                    try await fresh.importPackage(at: package.url)
                    #expect(try await fresh.contents().notes > 0)
                    #expect(try fresh.mediaFileNames().isEmpty)
                }
            }
        }
    }

    @Test("Supporting older Anki versions writes the older format, which imports the same")
    func olderVersions() async throws {
        for kind in [PackageKind.collectionPackage, .deckPackage] {
            try await withTemporaryCollection { store in
                try await store.importFixture(.collection)
                let spanish = try await store.deckID(named: "Languages::Spanish")
                let search = kind == .collectionPackage ? "" : "deck:Languages::Spanish"
                let original = try await store.snapshot(matching: search)
                let exports = try TemporaryFolder()
                let model = PackageExportModel(store: store, exportFolder: exports.url, decks: [spanish])
                model.kind = kind
                model.options.includeScheduling = true
                model.options.supportOlderVersions = true

                await model.export()

                let package = try #require(model.exportedPackage, "expected a finished export, got \(model.step)")
                // The older format stores the collection as "collection.anki21",
                // uncompressed; the current one as zstd "collection.anki21b".
                let entries = try zipEntryNames(package.url)
                #expect(entries.contains("collection.anki21"))
                #expect(!entries.contains("collection.anki21b"))
                try await withTemporaryCollection { fresh in
                    try await fresh.importPackage(at: package.url)
                    let imported = try await fresh.snapshot()
                    #expect(imported.differences(from: original) == [])
                    #expect(try fresh.mediaFileNames() == ["adios.m4a", "sol.png"])
                }
            }
        }
    }

    @Test("The current format is what desktop Anki 26.09 writes")
    func currentFormat() async throws {
        try await withTemporaryCollection { store in
            try await store.importFixture(.collection)
            let exports = try TemporaryFolder()
            let model = PackageExportModel(store: store, exportFolder: exports.url)

            await model.export()

            let package = try #require(model.exportedPackage, "expected a finished export, got \(model.step)")
            let entries = try zipEntryNames(package.url)
            #expect(entries.contains("meta"))
            #expect(entries.contains("collection.anki21b"))
            #expect(entries.contains("media"))
            // The same layout as the fixture written by the 26.09 core.
            #expect(Set(entries.filter { Int($0) == nil }) == Set(try zipEntryNames(FixturePackage.collection.url).filter { Int($0) == nil }))
        }
    }
}

extension CollectionSnapshot {
    var reviewCount: Int {
        notes.flatMap(\.cards).map(\.reviews.count).reduce(0, +)
    }
}

/// The names of the entries in a zip file, read from its central directory.
func zipEntryNames(_ url: URL) throws -> [String] {
    let data = try Data(contentsOf: url)
    let bytes = [UInt8](data)
    func uint16(_ offset: Int) -> Int { Int(bytes[offset]) | Int(bytes[offset + 1]) << 8 }
    func uint32(_ offset: Int) -> Int { uint16(offset) | uint16(offset + 2) << 16 }
    // End of central directory record: signature 0x06054b50.
    guard let end = stride(from: bytes.count - 22, through: 0, by: -1).first(where: {
        uint32($0) == 0x0605_4b50
    }) else { return [] }
    var offset = uint32(end + 16)
    var names: [String] = []
    for _ in 0..<uint16(end + 10) {
        guard uint32(offset) == 0x0201_4b50 else { break }
        let nameLength = uint16(offset + 28)
        let extraLength = uint16(offset + 30)
        let commentLength = uint16(offset + 32)
        names.append(String(decoding: bytes[(offset + 46)..<(offset + 46 + nameLength)], as: UTF8.self))
        offset += 46 + nameLength + extraLength + commentLength
    }
    return names
}

extension PackageExportModel {
    /// The package the last export wrote, once it has finished.
    var exportedPackage: ExportedPackage? {
        if case .finished(let package) = step { package } else { nil }
    }
}

extension CollectionStore {
    /// Imports a package as a learner would, through the core: a collection
    /// package replaces the collection; a deck package is merged in with its
    /// scheduling and deck presets.
    func importPackage(at url: URL) async throws {
        if url.pathExtension == "colpkg" {
            try await replace { core, location in
                try await core.importCollectionPackage(.with {
                    $0.colPath = location.collectionFile.path
                    $0.backupPath = url.path
                    $0.mediaFolder = location.mediaFolder.path
                    $0.mediaDb = location.mediaDatabase.path
                })
            }
        } else {
            try await modify(.importAnkiPackage(.with {
                $0.packagePath = url.path
                $0.options.withScheduling = true
                $0.options.withDeckConfigs = true
            }))
        }
    }
}
