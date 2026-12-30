@testable import BrowseFeature
import CollectionStore
import CollectionTesting
import Foundation
import Testing

@Suite("Browse chips")
struct BrowseChipTests {
    @Test("Each chip stands for one term of Anki's search syntax")
    func chipTerms() {
        #expect(BrowseChip.allCases.map(\.term) == [
            "is:due", "is:new", "is:learn", "-flag:0", "is:suspended", "added:1",
        ])
    }

    @Test("A chip adds its term after what the learner typed, and is then on",
          arguments: ["", "deck:Spanish", "gato", "tag:animals  deck:\"My Deck\"", "\"is:due\" with quotes"])
    func addingCombinesWithTypedText(typed: String) {
        for chip in BrowseChip.allCases where !SearchTerms.isActive(chip, in: typed) {
            let added = SearchTerms.toggling(chip, in: typed)
            #expect(added == (typed.isEmpty ? chip.term : typed + " " + chip.term))
            #expect(SearchTerms.isActive(chip, in: added))
        }
    }

    @Test("Toggling a chip twice gives back exactly what was typed",
          arguments: ["", "deck:Spanish", "front:*gato* -tag:done", "a or b", "(a or b) c", "  spaced   text ", "is:new"])
    func roundTrip(typed: String) {
        for chip in BrowseChip.allCases {
            let twice = SearchTerms.toggling(chip, in: SearchTerms.toggling(chip, in: typed))
            #expect(twice == typed, "\(chip.term) on “\(typed)” gave “\(twice)”")
        }
    }

    @Test("Chips combine with each other, and each comes off on its own")
    func chipsCombine() {
        var search = "deck:Spanish"
        search = SearchTerms.toggling(.dueToday, in: search)
        search = SearchTerms.toggling(.flagged, in: search)
        search = SearchTerms.toggling(.addedToday, in: search)
        #expect(search == "deck:Spanish is:due -flag:0 added:1")
        search = SearchTerms.toggling(.flagged, in: search)
        #expect(search == "deck:Spanish is:due added:1")
        #expect(!SearchTerms.isActive(.flagged, in: search))
        #expect(SearchTerms.isActive(.dueToday, in: search))
        search = SearchTerms.toggling(.dueToday, in: search)
        search = SearchTerms.toggling(.addedToday, in: search)
        #expect(search == "deck:Spanish")
    }

    @Test("A typed term counts as the chip's, in any case; one inside a group or negated does not")
    func recognizesTypedTerms() {
        #expect(SearchTerms.isActive(.dueToday, in: "IS:DUE gato"))
        #expect(SearchTerms.isActive(.suspended, in: "\"is:suspended\""))
        #expect(!SearchTerms.isActive(.dueToday, in: "-is:due"))
        #expect(!SearchTerms.isActive(.dueToday, in: "(is:due or is:new)"))
        #expect(!SearchTerms.isActive(.new, in: "\"front:is:new\""))
        // Taking off the typed term leaves the rest.
        #expect(SearchTerms.toggling(.dueToday, in: "IS:DUE gato") == "gato")
    }

    @Test("After a top-level OR, the chip applies to the whole search")
    func wrapsAlternatives() {
        let added = SearchTerms.toggling(.new, in: "gato or perro")
        #expect(added == "(gato or perro) is:new")
        #expect(SearchTerms.toggling(.new, in: added) == "gato or perro")
    }

    @Test("In a search with a top-level OR no term is a chip's or the Deck menu's, so none is taken out of it",
          arguments: ["is:new OR is:learn", "is:new or gato", "(gato)or(perro) is:new", "\"gato\"or is:new"])
    func alternativesBelongToNoChip(typed: String) {
        #expect(!SearchTerms.isActive(.new, in: typed))
        let added = SearchTerms.toggling(.new, in: typed)
        #expect(added == "(\(typed)) is:new")
        #expect(SearchTerms.isActive(.new, in: added))
        #expect(SearchTerms.toggling(.new, in: added) == typed)
    }

    @Test("All Decks leaves alternative decks alone, and choosing a deck applies to all of them")
    func alternativeDecks() {
        let typed = "deck:Spanish OR deck:French"
        #expect(SearchTerms.deck(in: typed) == nil)
        #expect(SearchTerms.settingDeck(nil, in: typed) == typed)
        let chosen = SearchTerms.settingDeck("German", in: typed)
        #expect(chosen == "(deck:Spanish OR deck:French) deck:\"German\"")
        #expect(SearchTerms.settingDeck(nil, in: chosen) == typed)
    }

    @Test("A term comes off with the “and” that joined it", arguments: [
        ("gato and is:new", "gato"),
        ("is:new AND gato", "gato"),
        ("gato and is:new and perro", "gato and perro"),
        ("gato is:new and perro", "gato perro"),
        ("is:new and is:new and gato", "gato"),
        ("is:new", ""),
        ("\"and\" is:new", "\"and\""),
        ("\"gato or perro\" is:new", "\"gato or perro\""),
        ("front:\"a or b\" and is:new", "front:\"a or b\""),
        ("-is:learn and is:new", "-is:learn"),
        ("(gato or perro) and is:new", "gato or perro"),
        ("gato\"is:new\"perro", "gato perro"),
        ("\"is:new\"(gato or perro) rojo", "(gato or perro) rojo"),
    ])
    func removesJoiningAnd(typed: String, rest: String) {
        #expect(SearchTerms.isActive(.new, in: typed))
        #expect(SearchTerms.toggling(.new, in: typed) == rest)
    }

    @Test("The deck chip writes deck:\"…\", escaping what Anki's syntax would read, and reads it back",
          arguments: ["Spanish", "Spanish::Verbs (irregular)", "a_b*c", "Say \"hi\"", #"back\slash"#, "N3 語彙", "-minus"])
    func deckTermRoundTrip(name: String) {
        let term = SearchTerms.deckTerm(name)
        #expect(term.hasPrefix("deck:\"") && term.hasSuffix("\""))
        #expect(SearchTerms.deck(in: term) == name)
        let search = SearchTerms.settingDeck(name, in: "gato is:due")
        #expect(search == "gato is:due " + term)
        #expect(SearchTerms.deck(in: search) == name)
        #expect(SearchTerms.settingDeck(nil, in: search) == "gato is:due")
    }

    @Test("Choosing another deck replaces the deck term where it was; typed deck terms are read too")
    func replacesDeck() {
        #expect(SearchTerms.deck(in: "deck:Spanish is:due") == "Spanish")
        #expect(SearchTerms.deck(in: "\"deck:My Deck\" is:due") == "My Deck")
        #expect(SearchTerms.deck(in: "-deck:Spanish") == nil)
        #expect(SearchTerms.deck(in: "gato") == nil)
        #expect(SearchTerms.settingDeck("French", in: "deck:Spanish is:due") == "deck:\"French\" is:due")
        #expect(SearchTerms.settingDeck("French", in: "deck:A gato deck:B") == "deck:\"French\" gato")
        #expect(SearchTerms.settingDeck(nil, in: "deck:A gato deck:B") == "gato")
        #expect(SearchTerms.settingDeck(nil, in: "gato") == "gato")
    }
}

@MainActor
@Suite("Browse chips in the browser", .timeLimit(.minutes(1)))
struct BrowseChipSearchTests {
    @Test("A chip searches with its term together with the typed search, and the core agrees")
    func chipsSearch() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let french = try await store.addDeck(named: "French")
            let perro = try await store.addBasicCard(front: "perro", back: "dog", inDeck: spanish)
            let gato = try await store.addBasicCard(front: "gato", back: "cat", inDeck: spanish)
            try await store.addBasicCard(front: "rojo", back: "red", inDeck: spanish)
            let chien = try await store.addBasicCard(front: "chien", back: "dog", inDeck: french)
            try await store.makeDueToday([perro, chien])
            try await store.suspend([gato])
            let model = CardBrowserModel(store: store)
            model.searchText = "deck:Spanish"
            await model.search()

            await model.toggle(.dueToday)
            #expect(model.searchText == "deck:Spanish is:due")
            #expect(model.isActive(.dueToday))
            #expect(await model.shownFronts() == ["perro"])

            await model.toggle(.dueToday)
            await model.toggle(.suspended)
            #expect(model.searchText == "deck:Spanish is:suspended")
            #expect(await model.shownFronts() == ["gato"])

            await model.toggle(.suspended)
            await model.toggle(.new)
            #expect(await model.shownFronts() == ["gato", "rojo"])
            await model.toggle(.addedToday)
            #expect(model.state == .loaded)
            #expect(await model.shownFronts() == ["gato", "rojo"])
        }
    }

    /// Searches Anki reads, with every way a term can stand in one.
    private nonisolated static let typedSearches = [
        "", "gato", "is:new", "\"is:new\"", "-is:new", "is:new OR is:learn", "is:due or is:new or gato",
        "is:new gato or perro", "gato and is:new", "is:new AND gato", "gato and is:new and deck:Spanish",
        "gato is:new and deck:Spanish", "is:new and is:new", "(is:new or is:due) and perro", "(is:new or is:due)",
        "(gato)or(is:new)", "\"gato\"or is:new", "\"gato\"and(is:new)", "-(is:new or gato)", "-(is:new) is:due",
        "\"gato or perro\" is:new", "front:\"gato or perro\" or is:new", "\"or\" is:new", "\"and\" and is:new",
        "gato\"is:new\"perro", "\"is:new\"(gato or perro)", "is:new(gato or perro)", #"\"or is:new"#,
        "deck:Spanish or deck:French", "deck:Spanish and deck:French", "deck:Spanish and is:new and deck:French",
        "deck:\"Spanish\" and gato", "gato\"deck:Spanish\"", "-deck:Spanish", "(deck:Spanish or deck:French) is:new",
        "  gato   or\tperro  ", "-flag:0 and added:1 is:suspended",
    ]

    @Test("Whatever is typed, a chip or deck narrows it and comes off again, in searches the core reads",
          arguments: typedSearches)
    func everyEditIsAValidSearch(typed: String) async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let french = try await store.addDeck(named: "French")
            let perro = try await store.addBasicCard(front: "perro", back: "dog", inDeck: spanish)
            let gato = try await store.addBasicCard(front: "gato", back: "cat", inDeck: spanish)
            try await store.addBasicCard(front: "gato perro", back: "both", inDeck: spanish)
            try await store.addBasicCard(front: "gato or perro", back: "either", inDeck: french)
            let chat = try await store.addBasicCard(front: "chat", back: "gato", inDeck: french)
            try await store.makeDueToday([perro, chat])
            try await store.suspend([gato])
            func cards(_ search: String) async throws -> Set<Int64> {
                _ = try await store.core.buildSearchString(.with { $0.parsableText = search })
                return Set(try await store.core.searchCards(.with { $0.search = search }).ids)
            }
            let all = try await cards(typed)

            for chip in BrowseChip.allCases {
                let matching = try await cards(chip.term)
                let toggled = SearchTerms.toggling(chip, in: typed)
                #expect(SearchTerms.isActive(chip, in: toggled) != SearchTerms.isActive(chip, in: typed))
                if SearchTerms.isActive(chip, in: typed) {
                    #expect(try await cards(toggled).intersection(matching) == all, "“\(typed)” became “\(toggled)”")
                } else {
                    #expect(try await cards(toggled) == all.intersection(matching), "“\(typed)” became “\(toggled)”")
                    #expect(try await cards(SearchTerms.toggling(chip, in: toggled)) == all)
                }
            }

            let chosen = SearchTerms.settingDeck("French", in: typed)
            #expect(SearchTerms.deck(in: chosen) == "French")
            #expect(try await cards(chosen).isSubset(of: cards("deck:French")), "“\(typed)” became “\(chosen)”")
            let anyDeck = SearchTerms.settingDeck(nil, in: typed)
            #expect(SearchTerms.deck(in: anyDeck) == nil)
            #expect(try await cards(anyDeck).isSuperset(of: all), "“\(typed)” became “\(anyDeck)”")
            if SearchTerms.deck(in: typed) == nil { #expect(anyDeck == typed) }
        }
    }

    @Test("The flagged chip finds cards with any Flag")
    func flaggedChip() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            let perro = try await store.addBasicCard(front: "perro", back: "dog", inDeck: deck)
            let gato = try await store.addBasicCard(front: "gato", back: "cat", inDeck: deck)
            try await store.addBasicCard(front: "rojo", back: "red", inDeck: deck)
            let model = CardBrowserModel(store: store)
            await model.search()
            model.selection = [perro]
            await model.perform(.flag(.red))
            model.selection = [gato]
            await model.perform(.flag(.purple))

            await model.toggle(.flagged)
            #expect(model.searchText == "-flag:0")
            #expect(await model.shownFronts() == ["gato", "perro"])
        }
    }

    @Test("Deck ▾ limits the search to a deck and its subdecks, whatever characters its name has")
    func deckChip() async throws {
        try await withTemporaryCollection { store in
            let verbs = try await store.addDeck(named: "Spanish::Verbs (irregular)")
            let odd = try await store.addDeck(named: "a_b*c")
            let other = try await store.addDeck(named: "axbyc")
            try await store.addBasicCard(front: "ser", back: "to be", inDeck: verbs)
            try await store.addBasicCard(front: "odd", back: "odd", inDeck: odd)
            try await store.addBasicCard(front: "other", back: "other", inDeck: other)
            let model = CardBrowserModel(store: store)
            model.searchText = "is:new"
            await model.search()

            await model.chooseDeck("Spanish::Verbs (irregular)")
            #expect(model.chosenDeck == "Spanish::Verbs (irregular)")
            #expect(model.state == .loaded)
            #expect(await model.shownFronts() == ["ser"])

            // Wildcards in a name match only themselves.
            await model.chooseDeck("a_b*c")
            #expect(model.searchText == #"is:new deck:"a\_b\*c""#)
            #expect(await model.shownFronts() == ["odd"])

            await model.chooseDeck(nil)
            #expect(model.searchText == "is:new")
            #expect(model.chosenDeck == nil)
            #expect(await model.shownFronts() == ["odd", "other", "ser"])
        }
    }

    @Test("A search typed with the curly quotes of iOS or a Chinese keyboard finds what straight quotes find")
    func curlyQuotes() async throws {
        let name = "BrowseChipTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try await withTemporaryCollection { store in
            let french = try await store.addDeck(named: "French Verbs")
            let nouns = try await store.addDeck(named: "French Nouns")
            let quoted = try await store.addDeck(named: "The “Cool” Deck")
            try await store.addBasicCard(front: "aller", back: "to go", inDeck: french)
            try await store.addBasicCard(front: "chat", back: "cat", inDeck: nouns)
            try await store.addBasicCard(front: "chouette", back: "cool", inDeck: quoted)
            let model = CardBrowserModel(store: store, defaults: defaults)

            for typed in ["deck:“French Verbs”", "deck:„French Verbs“", "deck:”French Verbs”"] {
                model.searchText = typed
                await model.submitSearch()
                #expect(await model.shownFronts() == ["aller"], "\(typed)")
                // The field shows the search that ran.
                #expect(model.searchText == #"deck:"French Verbs""#)
            }
            #expect(model.recentSearches == [#"deck:"French Verbs""#])

            // Its end typed again, on the same keyboard.
            model.searchText = model.searchText.replacing(#"Verbs""#, with: "Nouns”")
            await model.submitSearch()
            #expect(await model.shownFronts() == ["chat"])
            #expect(model.searchText == #"deck:"French Nouns""#)

            // Within straight quotes, curly ones belong to the name.
            await model.chooseDeck("The “Cool” Deck")
            model.searchText += " “chouette”"
            await model.submitSearch()
            #expect(model.searchText == #"deck:"The “Cool” Deck" "chouette""#)
            #expect(await model.shownFronts() == ["chouette"])

            // The Filters sheet has a search field of its own.
            await model.applyFilters([.new], query: "deck:“French Verbs”")
            #expect(await model.shownFronts() == ["aller"])
        }
    }

    @Test("Quotes around a term become straight, also in pairs of two kinds; those inside it stay", arguments: [
        (#"deck:"French Nouns”"#, #"deck:"French Nouns""#),
        (#"deck:“French Nouns" “to go”"#, #"deck:"French Nouns" "to go""#),
        (#"deck:"French Nouns” "to go""#, #"deck:"French Nouns" "to go""#),
        (#"deck:"French Nouns” or deck:"French Verbs”"#, #"deck:"French Nouns" or deck:"French Verbs""#),
        (#"(-"to go” or „to eat“) is:new"#, #"(-"to go" or "to eat") is:new"#),
        (#"deck:“French Verbs”is:new"#, #"deck:"French Verbs"is:new"#),
        (#"“to go”“to eat”"#, #""to go""to eat""#),
        (#""say \"hi\"”"#, #""say \"hi\"""#),
        (#"deck:"The “Cool” Deck" “chouette”"#, #"deck:"The “Cool” Deck" "chouette""#),
        (#"deck:"The “Cool” Deck”"#, #"deck:"The “Cool” Deck""#),
        (#"deck:“The “Cool” Deck”"#, #"deck:"The “Cool” Deck""#),
        (#"deck:"“Cool” Deck” “chouette”"#, #"deck:"“Cool” Deck" "chouette""#),
        (#"deck:"他说“好”了""#, #"deck:"他说“好”了""#),
        (#"deck:"7” Records" “chouette”"#, #"deck:"7” Records" "chouette""#),
        (#""say “hi” "perro"#, #""say “hi” "perro"#),
        (#"deck:"French “Nouns”"#, #"deck:"French “Nouns”"#),
        (#"deck:“他说“好”了”"#, #"deck:"他说“好”了""#),
        // Within a word, or without the other of the pair, they quote nothing.
        ("deck:“红宝书”词汇 is:new", "deck:“红宝书”词汇 is:new"),
        ("-deck:“红宝书”词汇 “to go”", #"-deck:“红宝书”词汇 "to go""#),
        ("deck:他说“好”了 or 他说“好”", "deck:他说“好”了 or 他说“好”"),
        ("7” tablet or 8” tablet", "7” tablet or 8” tablet"),
        ("“gato perro", "“gato perro"),
    ])
    func straightQuotes(typed: String, read: String) {
        #expect(SearchTerms.straightQuotes(in: typed) == read)
        #expect(SearchTerms.straightQuotes(in: read) == read)
    }

    @Test("A name with curly quotes, in a search the app wrote, stays that name in every search after it", arguments: [
        "“红宝书”词汇", "他说“好”了", "“Cool”", "“A”::“B”", "7”", "„Say \"hi\"“", "The “Cool” Deck",
    ])
    func writtenSearches(name: String) async throws {
        let suite = "BrowseChipTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: name)
            let other = try await store.addDeck(named: "Spanish")
            let tag = name.replacing(" ", with: "-")
            try await store.addBasicCard(front: "abandon", back: "to leave", inDeck: deck, tags: [tag])
            try await store.addBasicCard(front: "abate", back: "to lessen", inDeck: deck, tags: [tag])
            try await store.addBasicCard(front: "gato", back: "cat", inDeck: other)

            // Browse opened from the reviewer, and a word added to its search.
            let opened = CardBrowserModel(store: store, defaults: defaults)
            opened.showWrittenSearch(try await store.core.buildSearchString(.with { $0.deck = name }).val)
            await opened.search()
            #expect(await opened.shownFronts() == ["abandon", "abate"])
            opened.searchText += " abandon"
            await opened.submitSearch()
            #expect(await opened.shownFronts() == ["abandon"], "\(opened.searchText)")
            await opened.openRecentSearch(try #require(opened.recentSearches.first))
            #expect(await opened.shownFronts() == ["abandon"], "\(opened.searchText)")

            // Filters, a chip, and Filters again: nothing typed at all.
            let model = CardBrowserModel(store: store, defaults: defaults)
            await model.applyFilters([.deck(name), .tag(tag)])
            #expect(model.filterDraft.filters == [.deck(name), .tag(tag)])
            await model.toggle(.new)
            await model.applyFilters(model.filterDraft.filters, query: model.filterDraft.query)
            #expect(await model.shownFronts() == ["abandon", "abate"], "\(model.searchText)")
            await model.submitSearch()
            #expect(await model.shownFronts() == ["abandon", "abate"], "\(model.searchText)")

            await model.saveSearch(named: "Saved")
            await model.openSavedSearch(try #require(model.savedSearches.first))
            await model.submitSearch()
            #expect(await model.shownFronts() == ["abandon", "abate"], "\(model.searchText)")

            await model.applyFilters([.deck(name), .deck("Spanish")], query: "")
            await model.submitSearch()
            #expect(await model.shownFronts() == ["abandon", "abate", "gato"], "\(model.searchText)")
        }
    }

    @Test("Straight quotes around the terms that hold curly ones change nothing for the core", arguments: [
        ("deck:“Cool” is:new", #""deck:“Cool”" is:new"#),
        ("-note:“Cool”", #"-"note:“Cool”""#),
        ("(deck:“A OR -(tag:B” 7”)) gato", #"("deck:“A" OR -("tag:B”" "7”")) gato"#),
        (#"deck:\"“Cool”\""#, #""deck:\"“Cool”\"""#),
        (#""deck:The “Cool” Deck" front:"“Cool”""#, #""deck:The “Cool” Deck" front:"“Cool”""#),
        ("  gato -perro (rojo or -flag:0)", "  gato -perro (rojo or -flag:0)"),
        // Not a search the core reads; it still has to come out whole.
        (#"(“gato -"perro"#, #"("“gato" -"perro"#),
    ])
    func quotingCurlyTerms(written: String, shown: String) async throws {
        #expect(SearchTerms.quotingCurlyTerms(in: written) == shown)
        #expect(SearchTerms.quotingCurlyTerms(in: shown) == shown)
        #expect(SearchTerms.straightQuotes(in: shown) == shown)
        try await withTemporaryCollection { store in
            func read(_ search: String) async -> String? {
                try? await store.core.buildSearchString(.with { $0.parsableText = search }).val
            }
            #expect(await read(shown) == read(written))
        }
    }

    @Test("Submitted searches the core accepts are offered again, most recent first, once each")
    func recentSearches() async throws {
        let name = "BrowseChipTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish")
            try await store.addBasicCard(front: "perro", back: "dog", inDeck: deck)
            let model = CardBrowserModel(store: store, defaults: defaults)
            #expect(model.recentSearches.isEmpty)

            model.searchText = "perro"
            await model.submitSearch()
            model.searchText = "deck:Spanish"
            await model.submitSearch()
            // Not understood by the core: not remembered.
            model.searchText = "(perro"
            await model.submitSearch()
            model.searchText = "perro"
            await model.submitSearch()
            // A chip is not a submitted search.
            await model.toggle(.new)
            #expect(model.recentSearches == ["perro", "deck:Spanish"])

            await model.openRecentSearch("deck:Spanish")
            #expect(model.searchText == "deck:Spanish")
            #expect(model.recentSearches == ["deck:Spanish", "perro"])
            #expect(await model.shownFronts() == ["perro"])
        }
    }

    @Test("After a search that finds nothing, Clear Filters takes out the chips' terms and Search All Decks the deck, and no more",
          arguments: [CardBrowserModel.Mode.cards, .notes])
    func waysOutOfAnEmptyList(mode: CardBrowserModel.Mode) async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let french = try await store.addDeck(named: "French")
            try await store.addBasicCard(front: "perro", back: "dog", inDeck: spanish)
            try await store.addBasicCard(front: "chien", back: "dog", inDeck: french)
            let model = CardBrowserModel(store: store)
            await model.search()
            await model.setMode(mode)
            #expect(!model.searchedWithChips)
            #expect(model.searchedDeck == nil)

            model.searchText = "is:due (perro or gato) -flag:1 deck:French and is:suspended"
            await model.search()
            #expect(model.rowIDs.isEmpty)
            #expect(model.searchedWithChips)
            #expect(model.searchedDeck == "French")

            // What is offered goes with the results, not with a search being typed.
            let typed = model.searchText
            model.searchText = "perro"
            #expect(model.searchedWithChips)
            #expect(model.searchedDeck == "French")
            model.searchText = typed

            await model.clearChips()
            #expect(model.searchText == "(perro or gato) -flag:1 deck:French")
            #expect(model.searchedText == model.searchText)
            #expect(!model.searchedWithChips)
            #expect(model.rowIDs.isEmpty)

            await model.chooseDeck(nil)
            #expect(model.searchText == "(perro or gato) -flag:1")
            #expect(model.searchedDeck == nil)
            #expect(model.rowIDs.count == 1)
        }
    }

    @Test("Search All Decks keeps the chips, and Clear Filters a search without chips")
    func waysOutKeepTheRest() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            try await store.addDeck(named: "French")
            try await store.addBasicCard(front: "perro", back: "dog", inDeck: spanish)
            let model = CardBrowserModel(store: store)
            await model.toggle(.new)
            await model.chooseDeck("French")
            #expect(model.rowIDs.isEmpty)

            await model.chooseDeck(nil)
            #expect(model.searchText == "is:new")
            #expect(model.rowIDs.count == 1)

            model.searchText = "  zzz  or (is:new)"
            await model.clearChips()
            #expect(model.searchText == "  zzz  or (is:new)")
        }
    }
}
