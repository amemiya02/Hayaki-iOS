import AnkiCore
import AnkiProto
import CollectionStore
import Foundation

extension CardBrowserModel {
    /// Whether the chip's term is in the search field.
    public func isActive(_ chip: BrowseChip) -> Bool {
        SearchTerms.isActive(chip, in: searchText)
    }

    /// Adds the chip's term to what the learner typed, or takes it out, and
    /// searches.
    public func toggle(_ chip: BrowseChip) async {
        searchText = SearchTerms.toggling(chip, in: searchText)
        await search()
    }

    /// The deck the search field limits the search to, if any.
    public var chosenDeck: String? {
        SearchTerms.deck(in: searchText)
    }

    /// Limits the search to a deck and its subdecks, or to no deck, keeping
    /// the rest of what the learner typed, and searches.
    public func chooseDeck(_ name: String?) async {
        searchText = SearchTerms.settingDeck(name, in: searchText)
        await search()
    }

    /// Whether one of the chips limits the search whose results are shown.
    var searchedWithChips: Bool {
        BrowseChip.allCases.contains { SearchTerms.isActive($0, in: searchedText) }
    }

    /// Turns every chip off, keeping the rest of the search, and searches.
    func clearChips() async {
        searchText = BrowseChip.allCases.reduce(searchText) { search, chip in
            SearchTerms.isActive(chip, in: search) ? SearchTerms.toggling(chip, in: search) : search
        }
        await search()
    }

    /// Puts a search that the learner did not type in the search field, in a
    /// form whose curly quotes `submitSearch()` does not take for typed ones.
    func showWrittenSearch(_ search: String) {
        searchText = SearchSyntax.quotingCurlyTerms(in: search)
    }

    /// Runs the search the learner submitted from the search field, and
    /// remembers it among the recent searches once the core accepts it.
    public func submitSearch() async {
        let text = SearchSyntax.straightQuotes(in: searchText)
        searchText = text
        await search()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, state == .loaded, searchedText == text else { return }
        recentSearches = savedRecentSearches.remember(trimmed)
    }

    /// Runs one of the recent searches again.
    public func openRecentSearch(_ text: String) async {
        searchText = text
        await submitSearch()
    }

    func loadRecentSearches() {
        let saved = savedRecentSearches.load()
        if recentSearches != saved { recentSearches = saved }
    }

    /// The due labels of rows: of each card in cards mode, of each note's
    /// soonest card in notes mode. Read in one query for the page, with the
    /// collection's day from the scheduler.
    func dueLabels(for ids: [Int64], notesMode: Bool) async -> [Int64: DueLabel] {
        guard !ids.isEmpty, let timing = try? await store.core.schedTimingToday() else { return [:] }
        let key = notesMode ? "nid" : "id"
        let list = ids.map(String.init).joined(separator: ",")
        let sql = "select \(key), queue, type, due, odue, odid from cards where \(key) in (\(list))"
        let request: [String: Any] = ["kind": "query", "sql": sql, "args": [Any](), "first_row_only": false]
        guard let json = try? JSONSerialization.data(withJSONObject: request),
              var response = try? await store.core.runDbCommandProto(.with { $0.json = json }) else { return [:] }
        var rows = response.result.rows
        // The core hands over a large result a page at a time.
        while rows.count < Int(response.rowCount) {
            let sequence = response.sequenceNumber
            let index = Int64(rows.count)
            guard let page = try? await store.core.getNextResultPage(.with {
                $0.sequence = sequence
                $0.index = index
            }), !page.result.rows.isEmpty else { break }
            rows += page.result.rows
            response = page
        }
        var schedules: [Int64: [CardSchedule]] = [:]
        for row in rows {
            let values = row.fields.map { field -> Int64 in
                switch field.data {
                case .longValue(let value): value
                case .doubleValue(let value): Int64(value)
                case .stringValue(let value): Int64(value) ?? 0
                case .blobValue, nil: 0
                }
            }
            guard values.count == 6 else { continue }
            schedules[values[0], default: []].append(CardSchedule(
                queue: Int(values[1]), type: Int(values[2]), due: values[3],
                originalDue: values[4], originalDeckID: values[5]
            ))
        }
        let days = Int(timing.daysElapsed)
        let now = Int64(Date.now.timeIntervalSince1970)
        return schedules.compactMapValues { cards in
            notesMode
                ? DueLabel(note: cards, daysElapsed: days, now: now)
                : cards.first.map { DueLabel($0, daysElapsed: days, now: now) }
        }
    }
}
