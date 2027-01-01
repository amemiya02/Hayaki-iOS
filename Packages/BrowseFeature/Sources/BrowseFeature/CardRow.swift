import AnkiProto
import Foundation

/// One card as the browser lists it, with the text the core shows for it.
public struct CardRow: Identifiable, Equatable, Sendable {
    public let id: Int64
    /// The display text from the core, keyed by browser column.
    public let cells: [String: String]
    /// The texts of the row's two lines that have math in them, without its
    /// markup. Made once, as rows are drawn often.
    private let plainMath: [String: String]
    public var question: String { cells[Self.questionColumn] ?? cells[Self.sortFieldColumn] ?? "" }
    public var deck: String { cells[Self.deckColumn] ?? "" }
    public var due: String { cells[Self.dueColumn] ?? "" }
    /// The answer side without the question, as one line of text: the
    /// row's preview of what the card asks for.
    public var answer: String { cells[Self.answerColumn] ?? "" }
    /// In cards mode, the name of the card's Card Template ("Card 2"; for a
    /// cloze card "Cloze 3"), if that column is shown.
    public var template: String { cells[Self.templateColumn] ?? "" }

    /// When the card is due or which state it is in, colored by its queue;
    /// nil until read, or if the core could not say.
    public internal(set) var dueLabel: DueLabel?

    /// The flag of a flagged card, shown as a colored bar on its row.
    public var flag: Flag? {
        if case .flag(let flag) = mark { flag } else { nil }
    }

    /// Whether the row is dimmed: its card is suspended.
    public var isDimmed: Bool { mark == .suspended }

    /// Whether the card is suspended, or every card of the note. Read from the
    /// queue, because `mark` of a flagged or marked card names only that.
    public var isSuspended: Bool { dueLabel?.kind == .suspended }

    static let questionColumn = "question"
    static let sortFieldColumn = "noteFld"
    static let deckColumn = "deck"
    static let dueColumn = "cardDue"
    static let answerColumn = "answer"
    static let templateColumn = "template"
    /// The columns every row shows as its two lines, fetched whatever columns
    /// the learner chose: the sort field, then the answer and the deck. The
    /// due column is shown as the trailing ``dueLabel`` instead.
    static let summaryColumns = [sortFieldColumn, answerColumn, deckColumn, dueColumn]

    /// The shown columns the row lists as details: those its two lines and
    /// due label do not already show. In cards mode the Card Template is part
    /// of the second line, not a detail.
    public func detailColumns(_ columns: [BrowserColumn], cardsMode: Bool = true) -> [BrowserColumn] {
        columns.filter { column in
            !Self.summaryColumns.contains(column.id) && !(cardsMode && column.id == Self.templateColumn)
        }
    }

    /// The answer for the row's second line, on one line without stray
    /// spaces; empty when it only repeats the sort field, as the core's text
    /// does for cards whose answer is typed in.
    public func answerPreview(showsMediaFilenames: Bool) -> String {
        func oneLine(_ column: String) -> String {
            lineText(for: column, showsMediaFilenames: showsMediaFilenames).split(whereSeparator: \.isWhitespace)
                .joined(separator: " ")
        }
        let answer = oneLine(Self.answerColumn)
        return answer == oneLine(Self.sortFieldColumn) ? "" : answer
    }

    /// What the row's two lines say.
    ///
    /// - Parameters:
    ///   - searchedDeck: The Deck the list is limited to. A card in that very
    ///     Deck does not name it again; one in a subdeck does.
    ///   - deckNames: What to call each Deck, by its full name.
    func summary(
        showsMediaFilenames: Bool, showsTemplate: Bool, searchedDeck: String?, deckNames: [String: String]
    ) -> Summary {
        var front = lineText(for: Self.sortFieldColumn, showsMediaFilenames: showsMediaFilenames)
        if front.isEmpty { front = plainMath[Self.questionColumn] ?? question }
        if front.isEmpty { front = "–" }
        let answer = answerPreview(showsMediaFilenames: showsMediaFilenames)
        let template = showsTemplate ? template : ""
        return Summary(
            front: front, answer: answer,
            place: [deck == searchedDeck ? "" : deckNames[deck] ?? deck, template].filter { !$0.isEmpty },
            spoken: [front, answer, deck, template].filter { !$0.isEmpty }.joined(separator: ", ")
        )
    }

    /// The text of a row: its front, then "answer · Deck · Card Template".
    struct Summary: Equatable {
        let front: String
        /// Empty if there is nothing to preview.
        let answer: String
        /// The Deck and the Card Template, each only if the row names it.
        let place: [String]
        /// All of it for VoiceOver, with the Deck's full name.
        let spoken: String
    }

    /// The engine brackets audio filenames with speaker symbols. Dates,
    /// which the engine writes as ISO dates, are shown in the learner's
    /// locale.
    public func displayText(for column: String, showsMediaFilenames: Bool, locale: Locale = .current) -> String {
        shown(cells[column] ?? "", showsMediaFilenames: showsMediaFilenames, locale: locale)
    }

    /// The text of a column for one of the row's two lines, where math reads
    /// as text: "pH = 7.4", not "\(\mathrm{pH} = 7.4\)".
    private func lineText(for column: String, showsMediaFilenames: Bool) -> String {
        shown(plainMath[column] ?? cells[column] ?? "", showsMediaFilenames: showsMediaFilenames, locale: .current)
    }

    private func shown(_ text: String, showsMediaFilenames: Bool, locale: Locale) -> String {
        if let date = Self.localizedDate(text, locale: locale) { return date }
        // Rows are drawn often and few have audio, so look before running the regex.
        guard !showsMediaFilenames, text.unicodeScalars.contains("🔉") else { return text }
        return text.replacing(/🔉[^🔉]*🔉/, with: "")
    }

    /// The text with the math in it, between \( and \) or \[ and \], as plain
    /// text: without those marks, and with x for \mathrm{x} and \text{x}. Other
    /// commands stay as they are. Scanned by hand, since a regex looks for the
    /// closing mark anew from each opening one that has none.
    static func plainMath(in text: String) -> String {
        var plain = "", rest = text[...], searched = text.startIndex
        // The closing marks that the text has no more of.
        var missing: Set<Character> = []
        while let mark = text[searched...].firstIndex(of: "\\") {
            searched = text.index(after: mark)
            let closing: Character? = switch text[searched...].first {
            case "(": ")"
            case "[": "]"
            default: nil
            }
            guard let closing, !missing.contains(closing) else { continue }
            let math = text[text.index(after: searched)...]
            guard let end = firstMark(closing, in: math) else {
                missing.insert(closing)
                continue
            }
            plain += rest[..<mark]
            plain += withoutTextCommands(math[..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
            rest = math[end...].dropFirst(2)
            searched = rest.startIndex
        }
        return plain + rest
    }

    /// Where the first backslash is that this character follows.
    private static func firstMark(_ character: Character, in text: Substring) -> String.Index? {
        var rest = text
        while let mark = rest.firstIndex(of: "\\") {
            rest = rest[mark...].dropFirst()
            if rest.first == character { return mark }
        }
        return nil
    }

    /// Math with x for \mathrm{x} and \text{x}, where x may have braces of its
    /// own. Scanned by hand, which takes half the time of a regex.
    static func withoutTextCommands(_ math: Substring) -> String {
        var plain = "", rest = math
        // For each brace that is open, whether it goes with its command.
        var goes: [Bool] = []
        while let mark = rest.firstIndex(where: { $0 == "\\" || $0 == "{" || $0 == "}" }) {
            plain += rest[..<mark]
            rest = rest[mark...]
            if let command = [#"\mathrm{"#, #"\text{"#].first(where: { rest.hasPrefix($0) }) {
                goes.append(true)
                rest = rest.dropFirst(command.count)
                continue
            }
            // Every other command stays, and so does an escaped brace, which
            // opens or closes nothing.
            let kept = rest.prefix(rest.first == "\\" ? 2 : 1)
            if kept == "{" { goes.append(false) }
            if kept != "}" || goes.popLast() != true { plain += kept }
            rest = rest[kept.endIndex...]
        }
        return plain + rest
    }

    /// An ISO date ("2026-12-15") or date and time ("2026-12-15 @ 09:56"), as
    /// the engine writes them in local time, in the locale's own format;
    /// nil for any other text.
    static func localizedDate(_ text: String, locale: Locale = .current) -> String? {
        // The length rules out nearly every other text, for much less than the regex.
        guard [10, 18].contains(text.utf8.count),
              let match = text.wholeMatch(of: /(\d{4})-(\d{2})-(\d{2})(?: @ (\d{2}):(\d{2}))?/),
              let year = Int(match.output.1), let month = Int(match.output.2), let day = Int(match.output.3) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let components = DateComponents(
            year: year, month: month, day: day,
            hour: match.output.4.flatMap { Int($0) }, minute: match.output.5.flatMap { Int($0) }
        )
        guard let date = calendar.date(from: components) else { return nil }
        var style = Date.FormatStyle(date: .abbreviated, time: match.output.4 == nil ? .omitted : .shortened)
        style.locale = locale
        style.timeZone = .current
        return date.formatted(style)
    }
    /// How the core marks the card: flagged, marked, suspended or buried.
    public let mark: Mark

    public enum Mark: Equatable, Sendable {
        case none
        case flag(Flag)
        case marked
        case suspended
        case buried
    }

    /// The seven card flags, numbered as Anki numbers them.
    public enum Flag: Int, CaseIterable, Sendable {
        case red = 1, orange, green, blue, pink, turquoise, purple
    }

    init(id: Int64, _ row: Anki_Search_BrowserRow, columnIDs: [String]) {
        self.id = id
        cells = Dictionary(uniqueKeysWithValues: zip(columnIDs, row.cells.map(\.text)))
        plainMath = [Self.sortFieldColumn, Self.answerColumn, Self.questionColumn].reduce(into: [:]) { [cells] plain, column in
            guard let text = cells[column], text.utf8.contains(UInt8(ascii: "\\")) else { return }
            plain[column] = Self.plainMath(in: text)
        }
        mark = switch row.color {
        case .flagRed: .flag(.red)
        case .flagOrange: .flag(.orange)
        case .flagGreen: .flag(.green)
        case .flagBlue: .flag(.blue)
        case .flagPink: .flag(.pink)
        case .flagTurquoise: .flag(.turquoise)
        case .flagPurple: .flag(.purple)
        case .marked: .marked
        case .suspended: .suspended
        case .buried: .buried
        case .default, .UNRECOGNIZED: .none
        }
    }
}
