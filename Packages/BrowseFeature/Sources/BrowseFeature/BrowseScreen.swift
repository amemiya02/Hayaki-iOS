import CollectionStore
import HayakiAppearance
import DecksFeature
import NoteEditorFeature
import PackagesFeature
import StudyFeature
import SwiftUI

/// How the Browse section appears in the tab bar and sidebar.
public enum BrowseSection {
    public static var title: Text { Text("Browse", bundle: .module) }
    public static let systemImage = "magnifyingglass"
}

/// The Browse section: every card of the collection, searchable with Anki's
/// search syntax and sortable, each opening its card detail.
public struct BrowseScreen: View {
    private let store: CollectionStore
    @State private var model: CardBrowserModel
    @State private var initialCardID: Int64?
    /// Whether the learner is selecting cards to act on them together.
    @State private var isSelecting = false
    @State private var isMoving = false
    @State private var conversion: ConversionSelection?
    @State private var sheet: BrowseSheet?
    @State private var actionPrompt: BrowserActionPrompt?
    @State private var inspectedCard: CardLink?
    @AppStorage("browseTruncatesRows") private var truncatesRows = true
    /// The rows the learner asked to delete, while that waits for
    /// confirmation.
    @State private var deletion: Deletion?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.scenePhase) private var scenePhase
    /// The row shown beside the list on iPad.
    @State private var focusedRow: Int64?
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private var showsDetailColumn: Bool { horizontalSizeClass == .regular }
    #else
    // The Mac has one width class, so package tests set this instead.
    @Environment(\.showsBrowseDetailColumn) private var showsDetailColumn
    #endif
    /// The app's shared Add Note action; without one (Browse opened from the
    /// reviewer), Browse shows the note editor itself.
    @Environment(\.addNote) private var addNote

    public init(store: CollectionStore, initialSearch: String = "", initialCardID: Int64? = nil) {
        self.init(store: store, initialSearch: initialSearch, initialCardID: initialCardID, sheet: nil, inspectedCard: nil)
    }

    /// Package tests cannot tap, so they start with a sheet or a card open.
    init(
        store: CollectionStore, initialSearch: String = "", initialCardID: Int64? = nil,
        sheet: BrowseSheet?, inspectedCard: CardLink?
    ) {
        self.store = store
        let model = CardBrowserModel(store: store)
        model.showWrittenSearch(initialSearch)
        _model = State(initialValue: model)
        _initialCardID = State(initialValue: initialCardID)
        _sheet = State(initialValue: sheet)
        _inspectedCard = State(initialValue: inspectedCard)
    }

    public var body: some View {
        Group {
            if showsDetailColumn {
                // iPad: the list, and the selected card's preview beside it.
                NavigationSplitView {
                    browseColumn
                        .navigationDestination(item: $inspectedCard, destination: cardInfo)
                        .navigationSplitViewColumnWidth(min: 320, ideal: 400, max: 520)
                        #if os(iOS)
                        // A large title like the other tabs; in the split
                        // view's list column it would otherwise stay inline.
                        .navigationBarTitleDisplayMode(.large)
                        #endif
                } detail: {
                    BrowseDetailPane(store: store, model: model, rowID: focusedRow, browseEditor: editedCard)
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                NavigationStack(path: inspectedPath) {
                    browseColumn
                        .navigationDestination(for: CardLink.self, destination: cardInfo)
                }
            }
        }
        // Everything that opens over Browse is attached here, outside the
        // columns: SwiftUI makes those anew when the width class changes (a
        // large iPhone turned, an iPad window resized), and a note editor
        // among them would lose what was typed.
        .sheet(item: $sheet) { sheet in
            sheetContent(sheet)
        }
        .sheet(item: $actionPrompt) { prompt in
            BrowserActionSheet(prompt: prompt, model: model)
        }
        .sheet(isPresented: $isMoving) {
            MoveCardsSheet(model: model)
        }
        .sheet(item: $conversion) { selection in
            ChangeNoteTypeScreen(store: store, noteIDs: selection.noteIDs) {
                model.clearSelection()
                isSelecting = false
                await model.refreshResults()
            }
        }
        // An alert, as in Decks: a dialog would point at the list's
        // edge, next to the sidebar on iPad.
        .alert(
            Text("Delete \(deletion?.summary.noteCount ?? 0) Notes?", bundle: .module),
            isPresented: isConfirmingDeletion,
            presenting: deletion
        ) { deletion in
            Button(role: .destructive) {
                Task { await model.perform(.delete, on: deletion.rows, listedIn: deletion.mode) }
            } label: {
                Text("Delete", bundle: .module)
            }
            Button(role: .cancel) {} label: {
                Text("Cancel", bundle: .module)
            }
        } message: { deletion in
            Text("Deleting a card deletes its note, with the note's other cards: \(deletion.summary.cardCount) cards in all.", bundle: .module)
        }
        .task { await model.run() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.refreshOnReturnToForeground() } }
        }
    }

    private var browseColumn: some View {
        browseLayout
                .navigationTitle(title)
                .toolbar { toolbar }
                .selectingCards(isSelecting)
                .animation(.default, value: model.completedAction)
                .task(id: model.completedAction) {
                    // The undo offer goes away after a while, unless
                    // VoiceOver is on (reaching it may take longer).
                    guard model.completedAction != nil, !voiceOverEnabled else { return }
                    try? await Task.sleep(for: .seconds(10))
                    if !Task.isCancelled { model.dismissCompletedAction() }
                }
                .onChange(of: model.rowIDs.isEmpty) { _, isEmpty in
                    if isEmpty { isSelecting = false }
                }
                .onChange(of: model.rowIDs) { _, rowIDs in
                    if let focusedRow, !rowIDs.contains(focusedRow) { self.focusedRow = nil }
                }
                .onChange(of: model.mode) { focusedRow = nil }
    }

    private func cardInfo(_ link: CardLink) -> some View {
        CardInfoScreen(store: store, cardID: link.cardID, browseEditor: editedCard)
    }

    /// The open card as the path of the one-column stack, so that it is still
    /// open when the width class changes.
    private var inspectedPath: Binding<[CardLink]> {
        Binding {
            inspectedCard.map { [$0] } ?? []
        } set: { path in
            inspectedCard = path.last
        }
    }

    /// The card whose note is edited over Browse, for the screens in its
    /// columns that open the editor.
    private var editedCard: Binding<Int64?> {
        Binding {
            if case .editing(let cardID) = sheet { cardID } else { nil }
        } set: { cardID in
            sheet = cardID.map(BrowseSheet.editing)
        }
    }

    private var browseLayout: some View {
        VStack(spacing: 0) {
            if !isSelecting { BrowseChipBar(model: model) }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .inlineErrorBanner(failure)
            if let completed = model.completedAction {
                UndoBanner(model: model, completed: completed)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .hayakiBackground(.grouped)
        // Always in view: the chips write their search terms into it.
        .searchable(
            text: $model.searchText,
            placement: Self.searchPlacement,
            prompt: Text("Anki search, such as deck:Spanish", bundle: .module)
        )
        .searchSuggestions {
            // With an empty field, the searches submitted before.
            if model.searchText.isEmpty {
                ForEach(model.recentSearches, id: \.self) { recent in
                    Button {
                        Task { await model.openRecentSearch(recent) }
                    } label: {
                        Label {
                            Text(verbatim: recent)
                        } icon: {
                            Image(systemName: "clock.arrow.circlepath")
                        }
                    }
                    .accessibilityHint(Text("Recent search", bundle: .module))
                }
            }
        }
        .autocorrectionDisabled()
        #if os(iOS)
        .textInputAutocapitalization(.never)
        #endif
        // Like Anki, search when the learner submits, not on every keystroke:
        // half-typed searches are often not valid yet.
        .onSubmit(of: .search) {
            Task { await model.submitSearch() }
        }
        .onChange(of: model.searchText) {
            Task { await model.searchTextDidChange() }
        }
    }

    private static var searchPlacement: SearchFieldPlacement {
        #if os(iOS)
        .navigationBarDrawer(displayMode: .always)
        #else
        .automatic
        #endif
    }

    private var title: Text {
        isSelecting ? Text("\(model.selection.count) Selected", bundle: .module) : BrowseSection.title
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if isSelecting {
            ToolbarItem(placement: .cancellationAction) {
                if model.selection.count == model.rowIDs.count {
                    Button {
                        model.clearSelection()
                    } label: {
                        Text("Deselect All", bundle: .module)
                    }
                } else {
                    Button {
                        model.selectAll()
                    } label: {
                        Text("Select All", bundle: .module)
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    isSelecting = false
                    model.clearSelection()
                } label: {
                    Text("Done", bundle: .module)
                }
            }
            BulkActionBar(model: model, onMove: { isMoving = true }, onDelete: { askToDelete(model.selectedRows, listedIn: model.mode) }) {
                BulkActionMenu(
                    model: model,
                    prompt: $actionPrompt,
                    onEdit: { openFirstSelection(asInfo: false) },
                    onInfo: { openFirstSelection(asInfo: true) },
                    onPreview: { preview(selectedOnly: true) },
                    onExport: export,
                    onChangeNoteType: changeNoteType
                )
            }
        } else {
            // One glass capsule: Add Note and a menu with the rest.
            ToolbarItemGroup(placement: .primaryAction) {
                if addNote != nil {
                    AddNoteButton()
                } else {
                    AddNoteButton { sheet = .addNote }
                }
                configurationMenu
            }
        }
    }

    private struct ConversionSelection: Identifiable {
        let noteIDs: [Int64]
        var id: [Int64] { noteIDs }
    }

    private struct Deletion {
        let rows: [Int64]
        let mode: CardBrowserModel.Mode
        let summary: DeletionSummary
    }

    private var configurationMenu: some View {
        Menu {
            Button {
                isSelecting = true
            } label: {
                Label {
                    Text("Select", bundle: .module)
                } icon: { Image(systemName: "checkmark.circle") }
            }
            .disabled(model.rowIDs.isEmpty)
            BrowserUndoMenuAction(model: model)
            Divider()
            Button {
                sheet = .filters
            } label: {
                Label {
                    Text("Filters", bundle: .module)
                } icon: { Image(systemName: "line.3.horizontal.decrease") }
            }
            Button {
                sheet = .columns
            } label: {
                Label {
                    Text("Columns", bundle: .module)
                } icon: { Image(systemName: "tablecells") }
            }
            .disabled(model.availableColumns.isEmpty)
            Button {
                sheet = .savedSearches
            } label: {
                Label {
                    Text("Saved Searches", bundle: .module)
                } icon: { Image(systemName: "bookmark") }
            }
            Button {
                sheet = .flags
            } label: {
                Label {
                    Text("Rename Flags", bundle: .module)
                } icon: { Image(systemName: "flag") }
            }
            Toggle(isOn: $truncatesRows) { Text("Truncate Rows", bundle: .module) }
            Divider()
            Button {
                preview(selectedOnly: false)
            } label: {
                Label {
                    Text("Preview", bundle: .module)
                } icon: { Image(systemName: "eye") }
            }
            .disabled(model.rowIDs.isEmpty)
            Button {
                sheet = .filteredDeck(model.searchedText)
            } label: {
                Label {
                    Text("New Filtered Deck", bundle: .module)
                } icon: { Image(systemName: "line.3.horizontal.decrease.circle") }
            }
            .disabled(model.state != .loaded)
            Button {
                actionPrompt = .replace
            } label: {
                Label {
                    Text("Find and Replace", bundle: .module)
                } icon: { Image(systemName: "text.magnifyingglass") }
            }
        } label: {
            Label {
                Text("Browse Options", bundle: .module)
            } icon: { Image(systemName: "ellipsis") }
        }
    }

    @ViewBuilder
    private func sheetContent(_ sheet: BrowseSheet) -> some View {
        switch sheet {
        case .filters: BrowserFiltersSheet(model: model)
        case .columns: BrowserColumnsSheet(model: model)
        case .savedSearches: BrowserSavedSearchesSheet(model: model)
        case .flags: BrowserFlagLabelsSheet(model: model)
        case .filteredDeck(let search): FilteredDeckScreen(store: store, initialSearch: search)
        case .editing(let cardID):
            NoteEditorScreen(store: store, editingCardID: cardID) {
                // Its note is deleted: leave the card's details too.
                if inspectedCard?.cardID == cardID { inspectedCard = nil }
            }
        case .addNote: NoteEditorScreen(store: store)
        case .preview(let cardIDs): BrowserPreviewScreen(store: store, cardIDs: cardIDs)
        case .textExport(let selection): TextExportScreen(store: store, selection: selection)
        case .packageExport(let selection): PackageExportScreen(store: store, selection: selection)
        }
    }

    private func openFirstSelection(asInfo: Bool) {
        guard let row = model.rowIDs.first(where: model.selection.contains) else { return }
        open(row, listedIn: model.mode, asInfo: asInfo)
    }

    private func open(_ rowID: Int64, listedIn mode: CardBrowserModel.Mode, asInfo: Bool) {
        Task {
            guard let cardID = await model.cardID(forRow: rowID, listedIn: mode) else { return }
            if asInfo {
                inspectedCard = CardLink(cardID: cardID)
            } else {
                sheet = .editing(cardID)
            }
        }
    }

    private func changeNoteType() {
        Task {
            if let noteIDs = await model.selectedNoteIDs(), !noteIDs.isEmpty {
                conversion = ConversionSelection(noteIDs: noteIDs)
            }
        }
    }

    private func preview(selectedOnly: Bool) {
        Task {
            let ids = await model.previewCardIDs(selectedOnly: selectedOnly)
            if !ids.isEmpty { sheet = .preview(ids) }
        }
    }

    private func export(asPackage: Bool) {
        let ids = model.rowIDs.filter { model.selection.contains($0) }
        guard !ids.isEmpty else { return }
        let selection = model.mode == .cards ? ExportSelection.cards(ids) : .notes(ids)
        sheet = asPackage ? .packageExport(selection) : .textExport(selection)
    }

    private func askToDelete(_ rows: [Int64], listedIn mode: CardBrowserModel.Mode) {
        Task {
            deletion = await model.deletionSummary(of: rows, listedIn: mode)
                .map { Deletion(rows: rows, mode: mode, summary: $0) }
        }
    }

    private var isConfirmingDeletion: Binding<Bool> {
        Binding {
            deletion != nil
        } set: { isShown in
            if !isShown { deletion = nil }
        }
    }

    /// A bulk action that failed, shown as a banner above the results.
    private var failure: Binding<InlineError?> {
        Binding {
            model.failure.map { InlineError(title: Text("Could Not Change Cards", bundle: .module), message: $0) }
        } set: { error in
            if error == nil { model.failure = nil }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            // The shape of the results while the search runs.
            List(0..<12, id: \.self) { _ in
                CardRowContent(row: nil, columns: model.visibleColumns, truncates: true, flagLabel: nil)
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 16))
            }
            .hayakiScrollBackground()
            .browseListStyle()
            .scrollDisabled(true)
            .loadingPlaceholder()
        case .invalidSearch(let message):
            ContentUnavailableView {
                Label {
                    Text("Invalid Search", bundle: .module)
                } icon: {
                    Image(systemName: "exclamationmark.magnifyingglass")
                }
            } description: {
                Text(message)
            }
        case .failed(let message):
            ContentUnavailableView {
                Label {
                    Text("Could Not Show Cards", bundle: .module)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
            } description: {
                Text(message)
            } actions: {
                Button {
                    Task { await model.search() }
                } label: {
                    Text("Try Again", bundle: .module)
                }
            }
        case .loaded where model.rowIDs.isEmpty:
            if model.searchedText.isEmpty {
                ContentUnavailableView {
                    Label {
                        if model.mode == .cards {
                            Text("No Cards", bundle: .module)
                        } else {
                            Text("No Notes", bundle: .module)
                        }
                    } icon: {
                        Image(systemName: "rectangle.on.rectangle.slash")
                    }
                } description: {
                    if model.mode == .cards {
                        Text("Cards you add or import appear here.", bundle: .module)
                    } else {
                        Text("Notes you add or import appear here.", bundle: .module)
                    }
                }
            } else if model.searchedWithChips || model.searchedDeck != nil {
                // The spelling is not to blame: name the way out.
                ContentUnavailableView {
                    Label {
                        if model.mode == .cards {
                            Text("No Cards Match This Search", bundle: .module)
                        } else {
                            Text("No Notes Match This Search", bundle: .module)
                        }
                    } icon: {
                        Image(systemName: "magnifyingglass")
                    }
                } description: {
                    Text(verbatim: model.searchedText)
                } actions: {
                    if model.searchedWithChips {
                        Button {
                            Task { await model.clearChips() }
                        } label: {
                            Text("Clear Filters", bundle: .module)
                        }
                    }
                    if model.searchedDeck != nil {
                        Button {
                            Task { await model.chooseDeck(nil) }
                        } label: {
                            Text("Search All Decks", bundle: .module)
                        }
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            } else {
                ContentUnavailableView.search(text: model.searchedText)
            }
        case .loaded:
            ScrollViewReader { scrolling in
                resultList
                .hayakiScrollBackground()
                .browseListStyle()
                .accessibilityIdentifier("browse-results")
                .refreshable { await model.refreshResults() }
                .task(id: model.generation) {
                    guard let cardID = initialCardID else { return }
                    let rowID = await model.rowID(forCard: cardID)
                    guard !Task.isCancelled else { return }
                    initialCardID = nil
                    if let rowID { scrolling.scrollTo(rowID, anchor: .center) }
                }
            }
        }
    }
    /// One list throughout, so entering or leaving selection keeps its scroll
    /// position. While selecting it selects many rows; beside a detail column
    /// (iPad) it selects the one row shown there; otherwise rows open.
    private var resultList: some View {
        let lastRowID = model.rowIDs.last
        return List(model.rowIDs, id: \.self, selection: listSelection) { rowID in
            // Give List one row per ID without evaluating every row's controls up front.
            VStack(spacing: 0) {
                row(rowID)
            }
            // The Flag stripe sits near the leading edge, the text at the
            // usual 20-point margin.
            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 16))
            .tag(rowID)
            .accessibilityIdentifier(rowID == lastRowID ? "browse-last-result" : "browse-result")
        }
    }

    private var listSelection: Binding<Set<Int64>>? {
        if isSelecting { return $model.selection }
        guard showsDetailColumn else { return nil }
        return Binding {
            focusedRow.map { [$0] } ?? []
        } set: { rows in
            focusedRow = rows.first { $0 != focusedRow } ?? rows.first
        }
    }

    @ViewBuilder
    private func row(_ rowID: Int64) -> some View {
        let row = CardRowView(model: model, cardID: rowID, truncates: truncatesRows)
        let mode = model.mode
        if isSelecting {
            row
        } else {
            Group {
                if showsDetailColumn {
                    row
                } else if mode == .cards {
                    // The due label takes the trailing edge; the row still
                    // opens its card.
                    NavigationLink(value: CardLink(cardID: rowID)) { row }
                        .navigationLinkIndicatorVisibility(.hidden)
                } else {
                    Button {
                        open(rowID, listedIn: mode, asInfo: false)
                    } label: { row }
                    .buttonStyle(.plain)
                }
            }
            .modifier(CardRowActions(model: model, rowID: rowID, mode: mode, onDelete: { askToDelete([rowID], listedIn: mode) }) {
                rowMenu(rowID, mode: mode)
            })
        }
    }

    @ViewBuilder
    private func rowMenu(_ rowID: Int64, mode: CardBrowserModel.Mode) -> some View {
        Button { open(rowID, listedIn: mode, asInfo: false) } label: {
            Text("Edit Note", bundle: .module)
        }
        Button { open(rowID, listedIn: mode, asInfo: true) } label: {
            Text("Card Info", bundle: .module)
        }
        Button {
            guard mode == model.mode else { return }
            model.selection = [rowID]
            isSelecting = true
        } label: {
            Text("Select", bundle: .module)
        }
    }
}

enum BrowseSheet: Identifiable {
    case filters, columns, savedSearches, flags, editing(Int64), preview([Int64]), addNote
    case textExport(ExportSelection), packageExport(ExportSelection), filteredDeck(String)

    var id: Int {
        switch self {
        case .filters: 0
        case .columns: 1
        case .savedSearches: 2
        case .editing: 3
        case .preview: 4
        case .textExport: 5
        case .packageExport: 6
        case .flags: 7
        case .filteredDeck: 8
        case .addNote: 9
        }
    }
}

/// A card to show in the card detail.
struct CardLink: Hashable {
    let cardID: Int64
}

#if !os(iOS)
extension EnvironmentValues {
    @Entry var showsBrowseDetailColumn = false
}
#endif

private extension View {
    /// The rows on one rounded surface, close under the chips.
    @ViewBuilder
    func browseListStyle() -> some View {
        #if os(iOS)
        listStyle(.insetGrouped).contentMargins(.top, 4, for: .scrollContent)
        #else
        listStyle(.plain)
        #endif
    }

    /// While selecting, the list shows selection circles. (The package also
    /// builds for macOS so its tests run on the Mac.)
    @ViewBuilder
    func selectingCards(_ isSelecting: Bool) -> some View {
        #if os(iOS)
        environment(\.editMode, .constant(isSelecting ? .active : .inactive))
        #else
        self
        #endif
    }
}

/// Rows load the visible columns from the core in pages.
private struct CardRowView: View {
    let model: CardBrowserModel
    let cardID: Int64
    let truncates: Bool

    var body: some View {
        let row = model.row(for: cardID)
        CardRowContent(
            row: row, columns: model.visibleColumns, truncates: truncates, flagLabel: row?.flag.map(model.flagTitle),
            showsTemplate: model.mode == .cards && model.showsTemplateNames, cardsMode: model.mode == .cards,
            searchedDeck: model.searchedDeck, deckNames: model.deckNames
        )
            .redacted(reason: row == nil ? .placeholder : [])
            .task(id: RowVersion(cardID: cardID, generation: model.generation)) {
                await model.loadRow(cardID)
            }
    }

    private struct RowVersion: Hashable {
        let cardID: Int64
        let generation: Int
    }
}

/// A row of at least 64 points: a Flag stripe at the leading edge, the sort
/// field on up to two lines, then "answer · Deck" (and the Card Template where
/// the list mixes templates), and at the trailing edge when the card is due,
/// colored by its queue. Other columns the learner chose follow as a line of
/// details. At the accessibility text sizes the sort field takes up to three
/// lines, and the Deck and the due label have lines of their own below the
/// answer.
struct CardRowContent: View {
    let row: CardRow?
    let columns: [BrowserColumn]
    let truncates: Bool
    let flagLabel: Text?
    var showsTemplate = false
    var cardsMode = true
    var searchedDeck: String?
    var deckNames: [String: String] = [:]
    @AppStorage(AppearanceSettings.browseMediaFilenamesKey) private var showsMediaFilenames = false
    @AppStorage(AppearanceSettings.browseTextScaleKey) private var textScale = 1.0
    @ScaledMetric(relativeTo: .body) private var primarySize = 17.0
    @ScaledMetric(relativeTo: .subheadline) private var secondarySize = 15.0
    @ScaledMetric(relativeTo: .footnote) private var detailSize = 13.0
    @ScaledMetric(relativeTo: .body) private var rowHeight = 48.0
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let summary = row?.summary(
            showsMediaFilenames: showsMediaFilenames, showsTemplate: showsTemplate,
            searchedDeck: searchedDeck, deckNames: deckNames
        ) ?? .placeholder
        HStack(spacing: 8) {
            flagStripe
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: summary.front)
                    .font(.system(size: primarySize * textScale))
                    .foregroundStyle(row?.isDimmed == true ? SemanticColor.secondaryInk : Color.primary)
                    .lineLimit(truncates ? (isLargeText ? 3 : 2) : nil)
                    .accessibilityLabel(Text(verbatim: summary.spoken))
                secondLine(summary)
                    .font(.system(size: secondarySize * textScale))
                    .lineLimit(truncates ? 1 : nil)
                    .accessibilityHidden(true)
                if !details.isEmpty {
                    Text(verbatim: details.joined(separator: "  ·  "))
                        .font(.system(size: detailSize * textScale))
                        .foregroundStyle(SemanticColor.tertiaryInk)
                        .lineLimit(truncates ? 1 : nil)
                }
                if isLargeText {
                    HStack(spacing: 8) { markAndDueText }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !isLargeText { markAndDueText }
        }
        // With the list's insets, 64 points at the default text size; taller
        // with larger text.
        .frame(minHeight: rowHeight)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var isLargeText: Bool { dynamicTypeSize.isAccessibilitySize }

    @ViewBuilder
    private var markAndDueText: some View {
        if row?.mark == .marked {
            Image(systemName: "star.fill")
                .font(.footnote)
                .foregroundStyle(SemanticColor.secondaryInk)
                .accessibilityLabel(Text("Marked", bundle: .module))
        }
        dueText
    }

    /// A 4-point stripe in the Flag's color, named for VoiceOver, or an
    /// empty space of the same width so every row's text lines up.
    @ViewBuilder
    private var flagStripe: some View {
        if let flag = row?.flag {
            RoundedRectangle(cornerRadius: 2)
                .fill(flag.color)
                .frame(width: 4)
                .padding(.vertical, 2)
                .accessibilityElement()
                .accessibilityLabel(flagLabel ?? flag.label)
        } else {
            Color.clear
                .frame(width: 4)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var dueText: some View {
        if let label = row?.dueLabel {
            Text(verbatim: label.text(locale: locale))
                .font(.system(size: secondarySize * textScale))
                .monospacedDigit()
                .foregroundStyle(label.color)
                .lineLimit(isLargeText ? nil : 1)
                .fixedSize(horizontal: !isLargeText, vertical: true)
                .accessibilityLabel(Text(verbatim: label.spokenText(locale: locale)))
        } else if row == nil {
            Text(verbatim: "in 3d")
                .font(.system(size: secondarySize * textScale))
        }
    }

    /// The answer and where the card is, on one line. Where they may take more
    /// room (large text, or rows that are not truncated) and do not fit, the
    /// Deck starts a line of its own.
    @ViewBuilder
    private func secondLine(_ summary: CardRow.Summary) -> some View {
        if isLargeText || !truncates, !summary.answer.isEmpty, !summary.place.isEmpty {
            ViewThatFits(in: .horizontal) {
                SummaryLine(answer: summary.answer, place: summary.place)
                VStack(alignment: .leading, spacing: 2) {
                    SummaryLine(answer: summary.answer)
                    SummaryLine(place: summary.place)
                }
            }
        } else if !summary.answer.isEmpty || !summary.place.isEmpty {
            SummaryLine(answer: summary.answer, place: summary.place)
        }
    }

    private var details: [String] {
        guard let row else { return [] }
        return row.detailColumns(columns, cardsMode: cardsMode).compactMap { column in
            let value = row.displayText(for: column.id, showsMediaFilenames: showsMediaFilenames, locale: locale)
            return value.isEmpty ? nil : "\(column.label): \(value)"
        }
    }
}

extension CardRow.Summary {
    /// Placeholder text while the row loads, redacted by the row.
    static let placeholder = Self(front: "Loading card", answer: "Answer preview", place: ["Deck"], spoken: "")
}

/// "answer · Deck · Card Template" on one line, without the parts that are
/// missing.
private struct SummaryLine: View {
    var answer = ""
    var place: [String] = []

    var body: some View {
        SharedLine {
            if !answer.isEmpty {
                Text(verbatim: answer).foregroundStyle(SemanticColor.secondaryInk)
            }
            ForEach(place.indices, id: \.self) { index in
                Text(verbatim: index == 0 && answer.isEmpty ? place[index] : " · \(place[index])")
                    .foregroundStyle(SemanticColor.tertiaryInk)
            }
        }
    }
}

/// Texts side by side. Where they do not all fit, each after the first, from
/// the last on, keeps up to 45 percent of the room left, or more if the first
/// is short. So a long answer leaves the Deck in sight, and a long Deck the
/// Card Template.
struct SharedLine: Layout {
    static func widths(_ ideal: [CGFloat], in line: CGFloat) -> [CGFloat] {
        // Sums of widths are not exact, and a hair too little cuts a text.
        guard ideal.reduce(0, +) > line + 0.1 else { return ideal }
        var widths = ideal
        var room = line
        for index in ideal.indices.reversed() {
            widths[index] = min(ideal[index], index == 0 ? room : room * 0.45)
            room -= widths[index]
        }
        for index in ideal.indices {
            let more = min(ideal[index] - widths[index], room)
            widths[index] += more
            room -= more
        }
        return widths
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = dimensions(proposal.width, subviews)
        let ascent = lines.map { $0[.firstTextBaseline] }.max() ?? 0
        let descent = lines.map { $0.height - $0[.firstTextBaseline] }.max() ?? 0
        return CGSize(width: lines.reduce(0) { $0 + $1.width }, height: ascent + descent)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let lines = dimensions(bounds.width, subviews)
        let ascent = lines.map { $0[.firstTextBaseline] }.max() ?? 0
        var x = bounds.minX
        for (subview, line) in zip(subviews, lines) {
            subview.place(
                at: CGPoint(x: x, y: bounds.minY + ascent - line[.firstTextBaseline]),
                proposal: ProposedViewSize(width: line.width, height: nil)
            )
            x += line.width
        }
    }

    private func dimensions(_ width: CGFloat?, _ subviews: Subviews) -> [ViewDimensions] {
        let ideal = subviews.map { $0.sizeThatFits(.unspecified).width }
        let widths = width.map { Self.widths(ideal, in: $0) } ?? ideal
        return zip(subviews, widths).map { $0.dimensions(in: ProposedViewSize(width: $1, height: nil)) }
    }
}

/// Beside the list on iPad: a preview of the selected card, from which the
/// learner can also edit its note.
private struct BrowseDetailPane: View {
    let store: CollectionStore
    let model: CardBrowserModel
    let rowID: Int64?
    let browseEditor: Binding<Int64?>
    @State private var cardID: Int64?

    var body: some View {
        Group {
            if let cardID {
                BrowserPreviewScreen(store: store, cardIDs: [cardID], browseEditor: browseEditor)
            } else {
                ContentUnavailableView {
                    Label {
                        Text("No Card Selected", bundle: .module)
                    } icon: {
                        Image(systemName: "rectangle.on.rectangle")
                    }
                } description: {
                    Text("Select a card to preview it here.", bundle: .module)
                }
            }
        }
        .task(id: rowID) {
            guard let rowID else {
                cardID = nil
                return
            }
            let resolved = await model.cardID(forRow: rowID, listedIn: model.mode)
            if !Task.isCancelled { cardID = resolved }
        }
    }
}

extension DueLabel {
    /// The label's color: the queue's signal, or the secondary or lowest
    /// text tone.
    var color: Color {
        switch tone {
        case .signal(let signal): signal.color
        case .secondary: SemanticColor.secondaryInk
        case .tertiary: SemanticColor.tertiaryInk
        }
    }
}

extension CardRow.Flag {
    /// The Flag's color, as Android Hayaki tunes it: at least 4.5:1 on the
    /// app's backgrounds in light and dark mode.
    var color: Color { Color(browseLight: tones.light, dark: tones.dark) }

    /// The Flag's color behind white text, as swipe buttons have it: the
    /// darker of its two tones, whatever the appearance.
    var swipeTint: Color { Color(browseLight: tones.light, dark: tones.light) }

    private var tones: (light: UInt32, dark: UInt32) {
        switch self {
        case .red: (0xB3261E, 0xF2B8B5)
        case .orange: (0x8B5000, 0xF0C36D)
        case .green: (0x1B6E3A, 0x8BD8A0)
        case .blue: (0x1F5BC4, 0xA8C7FA)
        case .pink: (0xA3436F, 0xF2A9CB)
        case .turquoise: (0x006A66, 0x7DD3CC)
        case .purple: (0x6B4A8E, 0xCDB4F2)
        }
    }

    var label: Text {
        switch self {
        case .red: Text("Red flag", bundle: .module)
        case .orange: Text("Orange flag", bundle: .module)
        case .green: Text("Green flag", bundle: .module)
        case .blue: Text("Blue flag", bundle: .module)
        case .pink: Text("Pink flag", bundle: .module)
        case .turquoise: Text("Turquoise flag", bundle: .module)
        case .purple: Text("Purple flag", bundle: .module)
        }
    }
}

private extension Color {
    /// One sRGB value in light appearance and another in dark, resolved by
    /// the view it is drawn in.
    init(browseLight light: UInt32, dark: UInt32) {
        func component(_ rgb: UInt32, _ shift: UInt32) -> CGFloat {
            CGFloat((rgb >> shift) & 255) / 255
        }
        #if canImport(UIKit)
        self.init(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: component(rgb, 16), green: component(rgb, 8), blue: component(rgb, 0), alpha: 1)
        })
        #else
        self.init(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: component(rgb, 16), green: component(rgb, 8), blue: component(rgb, 0), alpha: 1)
        })
        #endif
    }
}
