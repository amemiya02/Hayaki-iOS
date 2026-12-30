/// A one-tap filter in Browse's chip row. Each chip stands for one term of
/// Anki's search syntax, which it adds to or removes from the search field,
/// so the learner always sees what is being searched and can refine it.
public enum BrowseChip: CaseIterable, Hashable, Sendable {
    case dueToday
    case new
    case learning
    case flagged
    case suspended
    case addedToday

    /// The chip's term in Anki's search syntax.
    public var term: String {
        switch self {
        case .dueToday: "is:due"
        case .new: "is:new"
        case .learning: "is:learn"
        case .flagged: "-flag:0"
        case .suspended: "is:suspended"
        case .addedToday: "added:1"
        }
    }
}

/// Reads and edits the top level of a search in Anki's syntax: the terms
/// joined by AND that the chip row adds and removes. Terms inside quotes or
/// parentheses are left alone, and so is a search with a top-level OR, where
/// no term limits the whole search. Every edit can be undone by the reverse
/// edit, giving back the text the learner typed.
public enum SearchTerms {
    /// One top-level term or operator and where it is in the search.
    struct Token {
        let text: Substring
        var range: Range<String.Index> { text.startIndex..<text.endIndex }
        // Anki reads a quoted "or" as text, not as an operator.
        var isOr: Bool { text.lowercased() == "or" }
        var isAnd: Bool { text.lowercased() == "and" }
    }

    /// The top-level terms and operators of a search, as Anki's parser splits
    /// them: at white space, and also where a quote or parenthesis begins or
    /// ends, so `(a)or(b)` is three.
    static func tokens(in search: String) -> [Token] {
        var tokens: [Token] = []
        var index = search.startIndex
        while index < search.endIndex {
            if search[index].isWhitespace {
                index = search.index(after: index)
            } else {
                let end = endOfTerm(in: search, from: index)
                tokens.append(Token(text: search[index..<end]))
                index = end
            }
        }
        return tokens
    }

    private static func endOfTerm(in search: String, from start: String.Index) -> String.Index {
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
    private static func endOfGroup(in search: String, from start: String.Index) -> String.Index? {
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

    /// The terms that each limit the whole search; none if it has a top-level
    /// OR, whose alternatives each limit only themselves.
    private static func limitingTerms(in search: String) -> [Token] {
        let all = tokens(in: search)
        return all.contains(where: \.isOr) ? [] : all
    }

    /// A term as Anki reads it, ignoring case and quotes around the whole term.
    private static func normalized(_ term: Substring) -> String {
        var text = term
        if text.count >= 2, text.first == "\"", text.last == "\"" {
            text = text.dropFirst().dropLast()
        }
        return text.lowercased()
    }

    /// The search with the curly quotes that iOS and Chinese keyboards type
    /// made straight where they begin or end quoted text, as Anki's syntax
    /// needs them; a pair may be one of each kind. Curly quotes within the
    /// text belong to it, as in a deck's name, and stay. So do those within a
    /// word, as in deck:“红宝书”词汇, and one without a partner, as in 7”.
    static func straightQuotes(in search: String) -> String {
        let typed = Array(search)
        var result = typed
        var rest = quotes(in: typed)[...]
        while let opening = rest.popFirst() {
            let isStraight = typed[opening] == "\""
            guard isStraight || beginsTerm(opening, in: result) else { continue }
            guard let closing = closingQuote(of: opening, among: rest, in: typed) else {
                // The core explains what is wrong with an unclosed straight quote.
                if isStraight { break }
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
    static func quotingCurlyTerms(in search: String) -> String {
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

    /// Whether the chip's term limits the whole search.
    public static func isActive(_ chip: BrowseChip, in search: String) -> Bool {
        limitingTerms(in: search).contains { normalized($0.text) == chip.term }
    }

    /// The search with the chip's term added if it was not there, or
    /// removed if it was.
    public static func toggling(_ chip: BrowseChip, in search: String) -> String {
        guard isActive(chip, in: search) else { return adding(chip.term, to: search) }
        return unwrapped(removingTerms(from: search) { normalized($0.text) == chip.term })
    }

    /// The deck the search is limited to, by its full name, if one of the
    /// terms that limit the whole search is `deck:`.
    public static func deck(in search: String) -> String? {
        limitingTerms(in: search).lazy.compactMap { deckName(in: $0.text) }.first
    }

    /// The search limited to a deck (and its subdecks), or to none. The first
    /// `deck:` term is replaced in place and any other removed.
    public static func settingDeck(_ name: String?, in search: String) -> String {
        let hasDeck = deck(in: search) != nil
        guard let name else {
            return hasDeck ? unwrapped(removingTerms(from: search) { deckName(in: $0.text) != nil }) : search
        }
        guard hasDeck else { return adding(deckTerm(name), to: search) }
        let single = removingTerms(from: search, keepingFirst: true) { deckName(in: $0.text) != nil }
        guard let first = tokens(in: single).first(where: { deckName(in: $0.text) != nil }) else { return single }
        return replacing(first.range, in: single, with: deckTerm(name))
    }

    /// `deck:"…"` for a deck's full name, with the characters that mean
    /// something in Anki's syntax escaped: backslash, quote, and the
    /// wildcards `*` and `_`.
    public static func deckTerm(_ name: String) -> String {
        var escaped = ""
        for character in name {
            if "\\\"*_".contains(character) { escaped.append("\\") }
            escaped.append(character)
        }
        return "deck:\"\(escaped)\""
    }

    /// The deck name of a top-level `deck:` term; nil for any other term,
    /// including a negated one.
    static func deckName(in term: Substring) -> String? {
        var text = term
        if text.count >= 2, text.first == "\"", text.last == "\"" {
            text = text.dropFirst().dropLast()
        }
        guard text.lowercased().hasPrefix("deck:") else { return nil }
        var value = text.dropFirst("deck:".count)
        if value.count >= 2, value.first == "\"", value.last == "\"" {
            value = value.dropFirst().dropLast()
        }
        guard !value.isEmpty else { return nil }
        var name = ""
        var escaped = false
        for character in value {
            if escaped {
                name.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else {
                name.append(character)
            }
        }
        return name
    }

    private static func adding(_ term: String, to search: String) -> String {
        let all = tokens(in: search)
        if all.isEmpty { return term }
        // "a or b" and a chip must read "(a or b) is:due", not "a or (b is:due)".
        let base = all.contains(where: \.isOr) ? "(\(search))" : search
        return base + " " + term
    }

    /// The search without the matching terms, each with the one space that
    /// separated it, so removing an added term gives back the old text. An
    /// explicit "and" that joined a term to its neighbor goes with it.
    private static func removingTerms(
        from search: String, keepingFirst: Bool = false, where matches: (Token) -> Bool
    ) -> String {
        var result = search
        while true {
            let all = tokens(in: result)
            let matching = all.indices.filter { matches(all[$0]) }
            guard let index = matching.last, matching.count > (keepingFirst ? 1 : 0) else { return result }
            var range = all[index].range
            if index > 0, all[index - 1].isAnd {
                range = all[index - 1].range.lowerBound..<range.upperBound
            } else if index + 1 < all.count, all[index + 1].isAnd {
                range = range.lowerBound..<all[index + 1].range.upperBound
            }
            if range.lowerBound > result.startIndex,
               case let before = result.index(before: range.lowerBound), result[before].isWhitespace {
                range = before..<range.upperBound
            } else if range.upperBound < result.endIndex, result[range.upperBound].isWhitespace {
                range = range.lowerBound..<result.index(after: range.upperBound)
            }
            result = replacing(range, in: result, with: "")
        }
    }

    /// Replaces part of a search, keeping a space between terms that only the
    /// replaced quotes separated, as in `gato"is:new"perro`.
    private static func replacing(_ range: Range<String.Index>, in search: String, with term: String) -> String {
        let before = search[..<range.lowerBound]
        let after = search[range.upperBound...]
        func joined(_ left: some StringProtocol, _ right: some StringProtocol) -> String {
            guard let last = left.last, let first = right.first, !last.isWhitespace, !first.isWhitespace else {
                return String(left) + String(right)
            }
            return String(left) + " " + String(right)
        }
        return joined(joined(before, term), after)
    }

    /// Takes off the parentheses `adding` put around "a or b", once the group
    /// stands alone.
    private static func unwrapped(_ search: String) -> String {
        guard search.first == "(", endOfGroup(in: search, from: search.startIndex) == search.endIndex else {
            return search
        }
        let inner = String(search.dropFirst().dropLast())
        return tokens(in: inner).contains(where: \.isOr) ? inner : search
    }
}
