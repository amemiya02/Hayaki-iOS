/// Searches in Anki's syntax, where they begin and end text with straight
/// quotes. Every field that takes one reads what was typed with
/// `straightQuotes(in:)`, and shows a search that the core or the app wrote
/// with `quotingCurlyTerms(in:)`.
public enum SearchSyntax {
    /// The search with the curly quotes that iOS and Chinese keyboards type
    /// made straight where they begin or end quoted text, as Anki's syntax
    /// needs them; a pair may be one of each kind. Curly quotes within the
    /// text belong to it, as in a deck's name, and stay. So do those within a
    /// word, as in deck:“红宝书”词汇, and one without a partner, as in 7”. But
    /// one that begins a term and is the last quote of all was never closed,
    /// and becomes the straight one that the core explains.
    public static func straightQuotes(in search: String) -> String {
        let typed = Array(search)
        var result = typed
        var rest = quotes(in: typed)[...]
        while let opening = rest.popFirst() {
            let isStraight = typed[opening] == "\""
            guard isStraight || beginsTerm(opening, in: result) else { continue }
            guard let closing = closingQuote(of: opening, among: rest, in: typed) else {
                if isStraight { break }
                if rest.isEmpty { result[opening] = "\"" }
                continue
            }
            result[opening] = "\""
            result[closing] = "\""
            rest = rest.drop { $0 <= closing }
        }
        return String(result)
    }

    /// A search that the core or the app wrote, with straight quotes around
    /// each term that holds curly ones. Anki reads it the same, but the core
    /// writes a deck named “Cool” as deck:“Cool”, which `straightQuotes` would
    /// take for a typed deck:"Cool".
    public static func quotingCurlyTerms(in search: String) -> String {
        var result = ""
        var index = search.startIndex
        while index < search.endIndex {
            var start = index
            let next = search.index(after: index)
            if search[index] == "-", next < search.endIndex { start = next }
            if search[start].isWhitespace || search[start] == "(" {
                let end = search.index(after: start)
                result += search[index..<end]
                index = end
                continue
            }
            let end = endOfTerm(in: search, from: start)
            let term = Array(search[start..<end])
            let quotes = quotes(in: term)
            let isBare = !quotes.isEmpty && !quotes.contains { term[$0] == "\"" }
            result += search[index..<start]
            result += isBare ? "\"" + String(term) + "\"" : String(term)
            index = end
        }
        return result
    }

    /// Where the straight and curly quotes are, without the escaped ones.
    private static func quotes(in text: [Character]) -> [Int] {
        var quotes: [Int] = []
        var isEscaped = false
        for (index, character) in text.enumerated() {
            if !isEscaped, "\"“”„".contains(character) { quotes.append(index) }
            isEscaped = !isEscaped && character == "\\"
        }
        return quotes
    }

    /// Whether Anki ends a term at the character.
    private static func separatesTerms(_ character: Character) -> Bool {
        character.isWhitespace || "()\"".contains(character)
    }

    /// Whether text quoted from here on is a term, or all that follows the
    /// colon in one, as in deck:"…".
    private static func beginsTerm(_ quote: Int, in search: [Character]) -> Bool {
        let start = search[..<quote].lastIndex(where: separatesTerms).map { $0 + 1 } ?? 0
        let head = search[start..<quote]
        return head.isEmpty || head == ["-"] || head.firstIndex(of: ":") == quote - 1
    }

    /// The quote, among those after it, that ends the text `opening` begins.
    private static func closingQuote(of opening: Int, among later: ArraySlice<Int>, in typed: [Character]) -> Int? {
        func beginsText(_ quote: Int) -> Bool {
            guard quote + 1 < typed.count, !typed[quote + 1].isWhitespace, typed[quote + 1] != ")" else { return false }
            return quote == 0 || typed[quote - 1].isWhitespace || "(-:\"“”„".contains(typed[quote - 1])
        }
        func endsTerm(_ quote: Int) -> Bool {
            quote + 1 == typed.count || separatesTerms(typed[quote + 1])
        }
        let straight = typed[opening] == "\"" ? later.first { typed[$0] == "\"" } : nil
        // A straight pair is as Anki reads it, unless its second quote looks
        // like the start of the next term: then the first may end in a curly one.
        if let straight, !beginsText(straight) { return straight }
        var depth = 0
        for quote in later {
            if beginsText(quote) || ("“„".contains(typed[quote]) && !endsTerm(quote)) {
                depth += 1
            } else if depth > 0 {
                depth -= 1
            } else if endsTerm(quote) || typed[opening..<quote].contains(where: \.isWhitespace) {
                return quote
            } else {
                // Text without a space, within a longer word, needs no quotes.
                break
            }
        }
        return straight
    }

    /// The end of the term or operator that starts at `start`, as Anki's
    /// parser splits them: at white space, and also where a quote or
    /// parenthesis begins or ends.
    public static func endOfTerm(in search: String, from start: String.Index) -> String.Index {
        var first = start
        if search[start] == "-" {
            let next = search.index(after: start)
            if next < search.endIndex, "(\"".contains(search[next]) { first = next }
        }
        switch search[first] {
        case "(": return endOfGroup(in: search, from: first) ?? search.endIndex
        case "\"": return endOfQuote(in: search, from: first) ?? search.endIndex
        case ")": return search.index(after: first)
        default: break
        }
        var index = first
        var colons = 0
        var last: Character?
        while index < search.endIndex {
            let character = search[index]
            if character == "\"" {
                // In deck:"…" the quoted part belongs to the term.
                guard colons == 1, last == ":" else { return index }
                return endOfQuote(in: search, from: index) ?? search.endIndex
            }
            if character.isWhitespace || character == "(" || character == ")" { return index }
            if character == ":" { colons += 1 }
            last = character
            index = search.index(after: index)
            if character == "\\", index < search.endIndex {
                index = search.index(after: index)
            }
        }
        return index
    }

    /// The end of the quoted text that starts at `start`; nil if it is unclosed.
    private static func endOfQuote(in search: String, from start: String.Index) -> String.Index? {
        var index = search.index(after: start)
        while index < search.endIndex {
            let character = search[index]
            index = search.index(after: index)
            if character == "\"" { return index }
            if character == "\\", index < search.endIndex { index = search.index(after: index) }
        }
        return nil
    }

    /// The end of the parenthesized group that starts at `start`; nil if it
    /// is unclosed.
    public static func endOfGroup(in search: String, from start: String.Index) -> String.Index? {
        var depth = 0
        var index = start
        while index < search.endIndex {
            let character = search[index]
            if character == "\"" {
                guard let end = endOfQuote(in: search, from: index) else { return nil }
                index = end
                continue
            }
            index = search.index(after: index)
            if character == "\\", index < search.endIndex {
                index = search.index(after: index)
            } else if character == "(" {
                depth += 1
            } else if character == ")" {
                depth -= 1
                if depth == 0 { return index }
            }
        }
        return nil
    }
}
