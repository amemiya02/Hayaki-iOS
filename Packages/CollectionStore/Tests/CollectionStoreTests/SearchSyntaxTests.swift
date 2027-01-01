import CollectionStore
import CollectionTesting
import Testing

@MainActor
@Suite("Searches in Anki's syntax")
struct SearchSyntaxTests {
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
        ("“gato “perro”", #"“gato "perro""#),
        // Never closed, which the core explains.
        ("“gato perro", #""gato perro"#),
        ("is:new -deck:“红宝书", #"is:new -deck:"红宝书"#),
        ("“红宝书” or 7” or „", #""红宝书" or 7” or ""#),
    ])
    func straightQuotes(typed: String, read: String) {
        #expect(SearchSyntax.straightQuotes(in: typed) == read)
        #expect(SearchSyntax.straightQuotes(in: read) == read)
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
        #expect(SearchSyntax.quotingCurlyTerms(in: written) == shown)
        #expect(SearchSyntax.quotingCurlyTerms(in: shown) == shown)
        #expect(SearchSyntax.straightQuotes(in: shown) == shown)
        try await withTemporaryCollection { store in
            func read(_ search: String) async -> String? {
                try? await store.core.buildSearchString(.with { $0.parsableText = search }).val
            }
            #expect(await read(shown) == read(written))
        }
    }
}
