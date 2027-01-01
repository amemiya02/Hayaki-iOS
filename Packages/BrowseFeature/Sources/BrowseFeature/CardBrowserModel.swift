import AnkiCore
import AnkiProto
import CollectionStore
import Foundation
import Observation

/// The browser: the cards or notes matching a search in Anki's search syntax,
/// in the chosen sort order.
///
/// A search asks the core only for the matching row ids, in order, which
/// stays fast with a very large collection. Each card's row is fetched from
/// the core when it is needed (`loadRow(_:)`, called as the row appears),
/// together with the rest of its page of rows, and kept until the next search
/// or change makes it stale.
///
/// The learner can select cards (`selection`) and act on all of them at once
/// (`perform(_:)`, in CardBrowserModel+BulkActions.swift), and reach common
/// searches through quick filters (CardBrowserModel+QuickFilters.swift).
@MainActor
@Observable
public final class CardBrowserModel {
    public enum State: Equatable {
        case loading
        case loaded
        /// The search could not be understood; `message` is the core's
        /// explanation.
        case invalidSearch(message: String)
        case failed(message: String)
    }

    public enum Mode: Hashable, Sendable {
        case cards
        case notes

        var defaultColumns: [String] {
            switch self {
            case .cards: ["noteFld", "template", "cardDue", "deck"]
            case .notes: ["noteFld", "note", "template", "noteTags"]
            }
        }
        var columnsKey: String { self == .cards ? "activeCols" : "activeNoteCols" }
        var sortColumnKey: String { self == .cards ? "sortType" : "noteSortType" }
        var sortReverseKey: String { self == .cards ? "sortBackwards" : "browserNoteSortBackwards" }
    }

    public private(set) var state: State = .loading
    public private(set) var mode: Mode = .cards
    @ObservationIgnored private var hasLoadedMode = false
    @ObservationIgnored private var sorts: [Mode: CardSort] = [:]

    private var columnSelections: [Mode: [String]] = [:]
    public private(set) var availableColumns: [BrowserColumn] = []
    public var visibleColumnIDs: [String] { columnSelections[mode] ?? mode.defaultColumns }
    public var visibleColumns: [BrowserColumn] {
        visibleColumnIDs.compactMap { id in availableColumns.first { $0.id == id } }
    }

    /// The columns fetched for each row: the shown ones, plus the sort
    /// field, deck and due date every row summarizes.
    var rowColumnIDs: [String] {
        let known = Set(availableColumns.map(\.id))
        let summary = CardRow.summaryColumns.filter { known.contains($0) && !visibleColumnIDs.contains($0) }
        return visibleColumnIDs + summary
    }

    /// The search in Anki's search syntax. Empty finds every card.
    public var searchText = ""
    /// The searches the learner submitted, most recent first, offered while
    /// the search field is empty. Kept for the profile across launches.
    public internal(set) var recentSearches: [String] = []
    @ObservationIgnored let savedRecentSearches: RecentSearches
    var filterSelection: (query: String, filters: [QuickFilter], builtQuery: String)?

    /// The order of the results. Change it with `setSort(_:)`.
    public private(set) var sort: CardSort = .default

    /// The columns the current row mode can be sorted by, named in the core's language.
    /// Empty until the first search.
    public private(set) var sortColumns: [SortColumn] = []

    /// The search that found `rowIDs`, which may differ from `searchText`
    /// while the learner edits it.
    public private(set) var searchedText = "" {
        didSet { searchedDeck = SearchTerms.deck(in: searchedText) }
    }

    /// The deck that search was limited to, if any.
    public private(set) var searchedDeck: String?

    /// The ids of the cards or notes matching the last search, in sort order.
    public private(set) var rowIDs: [Int64] = []

    /// Card IDs are available while Browse shows cards.
    public var cardIDs: [Int64] { mode == .cards ? rowIDs : [] }

    @ObservationIgnored private(set) var rowIndices: [Int64: Int] = [:]

    /// Selected row IDs. Every search keeps only the selected rows it still lists.
    public var selection: Set<Int64> = []

    /// The decks and tags the quick filters and the Move action offer. Empty
    /// until `loadChoices()`.
    public internal(set) var choices = BrowserChoices()
    /// What the rows call each deck of `choices`, by its full name.
    var deckNames: [String: String] = [:]

    /// The last bulk action, which `undoLastAction()` can undo; nil once it
    /// is undone or can no longer be.
    public internal(set) var completedAction: CompletedAction?
    private(set) var availableUndo: (name: String, step: UInt32)?

    /// Why the last bulk action or undo failed, in the core's words.
    public var failure: String?
    public internal(set) var isPerformingAction = false
    /// The actions that came while another one ran, in order.
    @ObservationIgnored var waitingActions: [CheckedContinuation<Void, Never>] = []

    public internal(set) var savedSearches: [SavedBrowserSearch] = []
    public internal(set) var flagNames: [CardRow.Flag: String] = [:]
    @ObservationIgnored var updatingSavedSearches = false

    @ObservationIgnored private var searchCount = 0
    @ObservationIgnored private var finishedSearch = 0
    @ObservationIgnored private var submittedSearch: String?
    @ObservationIgnored private var appearanceRevision: UInt64?
    /// When the collection's next day begins, after which the rows' relative
    /// due labels are a day off.
    @ObservationIgnored private var nextStudyDay = Date.distantFuture
    @ObservationIgnored var hasLoadedChoices = false
    @ObservationIgnored var hasLoadedFlagNames = false

    /// The rows fetched so far, by card id (bounded LRU cache).
    private var rows: [Int64: CachedRow] = [:]
    @ObservationIgnored private var rowAccessTick: UInt64 = 0
    private static let maxCachedRows = 1000

    /// Increases whenever the shown rows may be out of date, so rows already
    /// fetched are fetched again when next needed.
    public private(set) var generation = 0

    /// Whether the listed cards come from more than one Card Template, so a
    /// row names its card's template. Set once the fetched rows show two.
    public private(set) var showsTemplateNames = false
    @ObservationIgnored private var listedTemplates: Set<String> = []
    @ObservationIgnored private var listedTemplatesSearch: (text: String, mode: Mode)?

    /// The pages of rows being fetched, so a page is fetched once even when
    /// many of its rows appear at the same time.
    @ObservationIgnored private var pagesLoading: Set<PageKey> = []
    /// Earliest time a displayed `"in Xm"` learning due label ages by a minute.
    @ObservationIgnored private var nextTimedLabelRefresh: Date?
    /// How many calls of `run()` keep the list current.
    @ObservationIgnored private var runs = 0
    /// Refresh waiting for a study-day rollover or a timed learning due label.
    @ObservationIgnored private var timedRefresh: Task<Void, Never>?

    var nextLabelRefresh: Date {
        min(nextStudyDay, nextTimedLabelRefresh ?? nextStudyDay)
    }

    @ObservationIgnored let store: CollectionStore

    /// Changes after which the matching cards, their order or their rows may
    /// differ.
    private static let relevantChanges: CollectionChange = [
        .card, .note, .deck, .tag, .notetype, .browserTable, .noteText,
    ]

    /// How many rows are fetched together: about a few screens' worth, so
    /// scrolling rarely waits, while a search over a very large collection
    /// still fetches only what is shown.
    public static let pageSize = 50

    /// - Parameter defaults: Where the recent searches are kept.
    public init(store: CollectionStore, defaults: UserDefaults = .standard) {
        self.store = store
        savedRecentSearches = RecentSearches(folder: store.location.folder, defaults: defaults)
    }

    /// Runs the current search in the current sort order.
    public func search() async {
        submittedSearch = searchText
        await refreshResults()
    }

    /// Clearing the search field shows every card again, unless that search
    /// was already asked for, as by turning the last chip off.
    func searchTextDidChange() async {
        guard searchText.isEmpty, submittedSearch != "" else { return }
        await search()
    }

    /// Refreshes the displayed query without submitting any unfinished text.
    func refreshResults() async {
        let text = submittedSearch ?? searchText
        submittedSearch = text
        await search(text: text)
    }

    private func search(text: String) async {
        guard !Task.isCancelled else { return }
        // Searches can overlap (the learner submits while a change triggers
        // one); only the latest may update what is shown.
        searchCount += 1
        let thisSearch = searchCount
        do {
            if !hasLoadedMode {
                let notes = try await store.core.getConfigBool(.with { $0.key = .browserTableShowNotesMode }).val
                guard thisSearch == searchCount, !Task.isCancelled else { return }
                let savedMode: Mode = notes ? .notes : .cards
                if savedMode != mode { emptyList(for: savedMode) }
                hasLoadedMode = true
            }
            let mode = mode
            let available = try await store.core.allBrowserColumns().columns
            let known = Set(available.map(\.key))
            let availableSort = available.filter { column in
                let sorting = mode == .cards ? column.sortingCards : column.sortingNotes
                return sorting != .none
            }
            let order: CardSort
            if let remembered = sorts[mode] {
                order = remembered
            } else {
                let key = try await readConfig(String.self, key: mode.sortColumnKey)
                let reverse = try await readConfig(Bool.self, key: mode.sortReverseKey) ?? false
                order = key.flatMap { key in
                    availableSort.contains { $0.key == key } ? CardSort(column: key, reverse: reverse) : nil
                } ?? .default
            }
            let columns: [String]
            if let remembered = columnSelections[mode] {
                columns = remembered
            } else {
                let saved = try await readConfig([String].self, key: mode.columnsKey) ?? []
                let valid = Self.validColumns(saved, known: known)
                columns = valid.isEmpty ? mode.defaultColumns : valid
            }
            guard thisSearch == searchCount, !Task.isCancelled else { return }
            let request = Anki_Search_SearchRequest.with {
                $0.search = text
                $0.order = order.order
            }
            let found = try await (mode == .cards ? store.core.searchCards(request) : store.core.searchNotes(request))
            let undo = try await store.core.getUndoStatus()
            let timing = try await store.core.schedTimingToday()
            guard thisSearch == searchCount, !Task.isCancelled else { return }
            nextStudyDay = Date(timeIntervalSince1970: TimeInterval(timing.nextDayAt))
            availableUndo = undo.undo.isEmpty ? nil : (undo.undo, undo.lastStep)
            sorts[mode] = order
            sort = order
            columnSelections[mode] = columns
            availableColumns = available.map { column in
                BrowserColumn(id: column.key, label: mode == .cards ? column.cardsModeLabel : column.notesModeLabel)
            }
            sortColumns = availableSort.map { column in
                let sorting = mode == .cards ? column.sortingCards : column.sortingNotes
                let label = mode == .cards ? column.cardsModeLabel : column.notesModeLabel
                return SortColumn(id: column.key, label: label, startsDescending: sorting == .descending)
            }
            if rowIDs != found.ids {
                rowIDs = found.ids
                rowIndices = Dictionary(uniqueKeysWithValues: found.ids.enumerated().map { ($1, $0) })
            }
            if !selection.isEmpty { selection.formIntersection(found.ids) }
            if listedTemplatesSearch.map({ $0.text != text || $0.mode != mode }) ?? true {
                listedTemplatesSearch = (text, mode)
                listedTemplates = []
                if showsTemplateNames { showsTemplateNames = false }
            }
            searchedText = text
            finishedSearch = thisSearch
            appearanceRevision = store.changeRevision
            nextTimedLabelRefresh = nil
            generation += 1
            state = .loaded
            scheduleTimedRefresh()
        } catch where error.kind == .searchError {
            guard thisSearch == searchCount, !Task.isCancelled else { return }
            rowIDs = []
            rowIndices = [:]
            rows.removeAll()
            selection = []
            searchedText = text
            finishedSearch = thisSearch
            availableUndo = nil
            state = .invalidSearch(message: error.message)
        } catch {
            guard thisSearch == searchCount, !Task.isCancelled else { return }
            availableUndo = nil
            state = .failed(message: error.message)
        }
    }

    /// Switches between one row per card and one row per note.
    public func setMode(_ newMode: Mode) async {
        guard newMode != mode else { return }
        searchCount += 1
        let change = searchCount
        hasLoadedMode = true
        emptyList(for: newMode)

        do {
            _ = try await store.core.setConfigBool(.with {
                $0.key = .browserTableShowNotesMode
                $0.value = newMode == .notes
            })
        } catch {
            guard change == searchCount else { return }
            state = .failed(message: error.message)
            return
        }
        guard change == searchCount else { return }
        await refreshResults()
    }

    /// Changes the mode and lists nothing until the next search. The rows go
    /// together with their mode, because a card and a note can have the same
    /// ID: read in the new mode, a row would be another note.
    private func emptyList(for newMode: Mode) {
        mode = newMode
        sort = sorts[newMode] ?? .default
        availableColumns = []
        sortColumns = []
        state = .loading
        rowIDs = []
        rowIndices = [:]
        rows.removeAll()
        selection = []
        generation += 1
    }

    /// Sets the displayed columns, in the learner's chosen order.
    public func setColumns(_ columnIDs: [String]) async {
        let columns = Self.validColumns(columnIDs, known: Set(availableColumns.map(\.id)))
        guard !columns.isEmpty, columns != visibleColumnIDs else { return }
        let mode = mode
        do {
            try await writeConfig(columns, key: mode.columnsKey)
            columnSelections[mode] = columns
            if self.mode == mode { await refreshResults() }
        } catch {
            failure = error.localizedDescription
        }
    }

    /// Sorts rows differently and searches again.
    public func setSort(_ newSort: CardSort) async {
        let mode = mode
        sort = newSort
        sorts[mode] = newSort
        do {
            try await writeConfig(newSort.column, key: mode.sortColumnKey)
            if sorts[mode] == newSort {
                try await writeConfig(newSort.reverse, key: mode.sortReverseKey)
            }
        } catch {
            failure = error.localizedDescription
        }
        if self.mode == mode { await refreshResults() }
    }

    private static func validColumns(_ requested: [String], known: Set<String>) -> [String] {
        var remaining = known
        return requested.filter { remaining.remove($0) != nil }
    }

    func readConfig<Value: Decodable>(_ type: Value.Type, key: String) async throws(CoreError) -> Value? {
        do {
            let json = try await store.core.getConfigJson(.with { $0.val = key }).json
            return try? JSONDecoder().decode(type, from: json)
        } catch where error.kind == .notFoundError {
            return nil
        }
    }

    func writeConfig(_ value: some Encodable, key: String) async throws {
        let json = try JSONEncoder().encode(value)
        _ = try await store.core.setConfigJson(.with {
            $0.key = key
            $0.valueJson = json
        })
    }

    /// Sorts the cards by another column, in that column's natural first
    /// order, and searches again.
    public func sortBy(_ column: SortColumn) async {
        await setSort(CardSort(column: column.id, reverse: column.startsDescending))
    }

    func rowID(forCard cardID: Int64) async -> Int64? {
        let generation = generation
        let id: Int64
        switch mode {
        case .cards: id = cardID
        case .notes:
            guard let card = try? await store.core.getCard(.with { $0.cid = cardID }) else { return nil }
            id = card.noteID
        }
        guard generation == self.generation, rowIndices[id] != nil else { return nil }
        return id
    }

    /// The row of a card, if it has been fetched.
    public func row(for cardID: Int64) -> CardRow? {
        rows[cardID]?.row
    }

    /// Fetches a card's row from the core unless an up-to-date one is kept,
    /// with the rest of its page of rows (`pageSize` rows of `cardIDs`), so
    /// scrolling fetches rows a page at a time.
    public func loadRow(_ cardID: Int64) async {
        guard finishedSearch == searchCount else { return }
        if let cached = rows[cardID], cached.generation == generation { return }
        guard let index = rowIndices[cardID] else { return }
        let page = index / Self.pageSize
        let key = PageKey(page: page, generation: generation)
        guard !pagesLoading.contains(key) else { return }
        pagesLoading.insert(key)
        defer { pagesLoading.remove(key) }
        let start = page * Self.pageSize
        let ids = rowIDs[start ..< min(start + Self.pageSize, rowIDs.count)]
            .filter { rows[$0]?.generation != generation }
        await loadRows(ids)
    }

    /// Fetches rows from the core and applies the whole page in a single
    /// `@Observable` mutation (50x fewer SwiftUI observation notifications)
    /// while bounding cache memory to `maxCachedRows`.
    private func loadRows(_ ids: [Int64]) async {
        let generation = generation
        let search = searchCount
        let columns = rowColumnIDs
        let notesMode = mode == .notes
        guard !ids.isEmpty,
              let fetched = try? await store.core.browserRows(ids: ids, columns: columns, notesMode: notesMode),
              generation == self.generation, search == searchCount else { return }
        let labels = await dueLabels(for: ids, notesMode: notesMode)
        guard generation == self.generation, search == searchCount else { return }
        rowAccessTick &+= 1
        let tick = rowAccessTick
        var updated = rows
        var hasTimedLabel = false
        for id in ids {
            updated[id] = fetched[id].map {
                var row = CardRow(id: id, $0, columnIDs: columns)
                row.dueLabel = labels[id]
                if case .inSeconds = row.dueLabel?.timing { hasTimedLabel = true }
                return CachedRow(row: row, generation: generation, tick: tick)
            }
        }
        if hasTimedLabel {
            let nextTick = Date.now.addingTimeInterval(60)
            nextTimedLabelRefresh = min(nextTimedLabelRefresh ?? nextTick, nextTick)
            scheduleTimedRefresh()
        }
        if !notesMode, !showsTemplateNames, let column = columns.firstIndex(of: CardRow.templateColumn) {
            for row in fetched.values where column < row.cells.count {
                listedTemplates.insert(row.cells[column].text)
            }
            if listedTemplates.count > 1 { showsTemplateNames = true }
        }
        if updated.count > Self.maxCachedRows {
            let excess = updated.count - Self.maxCachedRows
            let victims = updated
                .sorted { $0.value.tick < $1.value.tick }
                .prefix(excess)
                .map(\.key)
            for key in victims {
                updated.removeValue(forKey: key)
            }
        }
        rows = updated
    }

    /// Selects every listed card.
    public func selectAll() {
        selection = Set(rowIDs)
    }

    /// Selects no card.
    public func clearSelection() {
        selection = []
    }

    /// Shows the cards matching the search, then keeps the list current
    /// whenever the collection changes in a way that could alter it, until the
    /// calling task is cancelled. The browse screen runs this in its `.task`.
    public func run() async {
        runs += 1
        defer {
            runs -= 1
            if runs == 0 {
                timedRefresh?.cancel()
                timedRefresh = nil
            }
        }
        let changes = store.changes()
        loadRecentSearches()
        await refreshOnAppearance()
        scheduleTimedRefresh()
        for await change in changes where !change.isDisjoint(with: Self.relevantChanges) {
            guard !Task.isCancelled else { return }
            if change == .everything {
                hasLoadedMode = false
                sorts.removeAll()
                columnSelections.removeAll()
                selection.removeAll()
                completedAction = nil
                await loadFlagNames()
            }
            await refreshResults()
            if !change.isDisjoint(with: [.deck, .tag, .note, .notetype]) {
                await loadChoices()
            }
        }
    }

    private func scheduleTimedRefresh() {
        timedRefresh?.cancel()
        timedRefresh = nil
        guard runs > 0, state == .loaded else { return }
        let target = nextLabelRefresh
        guard target < .distantFuture else { return }
        timedRefresh = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(target.timeIntervalSinceNow, 1)))
            guard !Task.isCancelled, let self, store.allowsNewProfileWork else { return }
            await refreshResults()
        }
    }

    func refreshOnAppearance(now: Date = .now) async {
        guard !Task.isCancelled else { return }
        // SwiftUI restarts the view task on return to the tab. Keep the list and
        // its fetched pages if neither the collection nor its due labels aged
        // while away.
        let revision = store.changeRevision
        let isStale = appearanceRevision != revision || finishedSearch != searchCount || now >= nextLabelRefresh
        if isStale { await refreshResults() }
        // The learner may have left last time before these were loaded.
        if isStale || !hasLoadedChoices { await loadChoices() }
        if isStale || !hasLoadedFlagNames { await loadFlagNames() }
        if isStale, !Task.isCancelled, finishedSearch == searchCount { appearanceRevision = revision }
    }

    /// Refreshes the rows' relative due labels if the collection's next day
    /// began or a learning due label aged while the app was in the background.
    func refreshOnReturnToForeground(now: Date = .now) async {
        guard now >= nextLabelRefresh else { return }
        await refreshResults()
    }

    private struct CachedRow {
        let row: CardRow
        let generation: Int
        let tick: UInt64
    }

    private struct PageKey: Hashable {
        let page: Int
        let generation: Int
    }
}
