import CollectionStore
import DeckOptionsFeature
import HayakiAppearance
import PackagesFeature
import StudyFeature
import SwiftUI

/// Something to open on the deck list, asked for from outside it: a deck
/// link, or the Study action on another tab.
public struct DeckPresentation: Identifiable, Equatable, Sendable {
    public enum Action: Equatable, Sendable {
        /// Study the deck.
        case study
        /// Open the deck's options.
        case options
        /// Open Custom Study for the deck.
        case customStudy
        /// Study the current deck, or the first with cards left today.
        case studyAll
    }

    public let id = UUID()
    /// The deck to open; nil with `.studyAll`.
    public let deckID: Int64?
    public let action: Action

    public var showsOptions: Bool { action == .options }

    public init(deckID: Int64, showsOptions: Bool) {
        self.init(deckID: deckID, action: showsOptions ? .options : .study)
    }

    public init(deckID: Int64, action: Action) {
        self.deckID = deckID
        self.action = action
    }

    private init(allDecks action: Action) {
        deckID = nil
        self.action = action
    }

    /// What the Study action asks for: the current deck first, then every
    /// deck with cards left today through Continue.
    public static var studyAll: DeckPresentation { DeckPresentation(allDecks: .studyAll) }
}

/// The Decks section: the Today strip, then every deck as a nested list with
/// today's counts. Tapping a deck starts studying it, full screen. A
/// collection without decks shows the owner's welcome instead.
///
/// The owner keeps `model` current with ``DeckListModel/run()`` while the
/// screen can be seen, so the Study action on other tabs stays current too.
public struct DeckListScreen<SyncControl: View, Welcome: View>: View {
    private let model: DeckListModel
    @State private var studying: StudyDeck?
    @State private var optionsDeck: DeckNode?
    @State private var actions: DeckActionRequest
    @Binding private var presentation: DeckPresentation?
    /// Where the column headers sit in the list, so a copy can stay at the
    /// top once they scroll under the bar. Only that copy reads it, so
    /// scrolling does not redraw the list.
    @State private var headerPosition = ColumnHeaderPosition()
    @AppStorage(DeckBackground.revisionKey) private var backgroundRevision = ""
    @State private var backgroundImage: CGImage?
    @AppStorage(DeckBackgroundStyle.dimmingKey) private var backgroundDimming = DeckBackgroundStyle.defaultDimming
    @AppStorage(DeckBackgroundStyle.rowOpacityKey) private var rowOpacity = DeckBackgroundStyle.defaultRowOpacity
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let profileID: UUID?
    private let onStudyingChange: (Bool) -> Void
    private let syncControl: SyncControl
    private let welcome: (_ createDeck: @escaping () -> Void) -> Welcome

    /// - Parameter welcome: What a collection without decks shows. It gets the
    ///   action that asks for a new deck's name.
    public init(
        model: DeckListModel,
        profileID: UUID? = nil,
        presentation: Binding<DeckPresentation?> = .constant(nil),
        onStudyingChange: @escaping (Bool) -> Void = { _ in },
        @ViewBuilder syncControl: () -> SyncControl,
        @ViewBuilder welcome: @escaping (_ createDeck: @escaping () -> Void) -> Welcome
    ) {
        self.model = model
        self.profileID = profileID
        self.onStudyingChange = onStudyingChange
        self.syncControl = syncControl()
        self.welcome = welcome
        _presentation = presentation
        _actions = State(initialValue: DeckActionRequest(profileID: profileID))
    }

    private var store: CollectionStore { model.store }

    public var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { deckBackground }
                .navigationTitle(Text("Decks", bundle: .module))
                #if os(iOS)
                // The large title collapses as the list scrolls. The welcome
                // has a title of its own.
                .toolbarTitleDisplayMode(model.hasNoDecks ? .inline : .large)
                #endif
                .toolbar(removing: model.hasNoDecks ? .title : nil)
                .toolbar {
                    // One glass capsule: Sync (with an account), Add Note and
                    // the overflow menu with the rest.
                    ToolbarItemGroup(placement: .primaryAction) {
                        syncControl
                        AddNoteButton()
                        optionsMenu
                    }
                }
                .deckManagement(model, request: actions) { deck in
                    model.select(deck.id)
                    studying = deck
                }
        }
        .packageSheets(store: store)
        .task(id: backgroundRevision) {
            let image = await DeckBackground(collectionFolder: store.location.folder).image()
            if !Task.isCancelled { backgroundImage = image }
        }
        .onChange(of: presentation, initial: true) { _, _ in openRequestedDeck() }
        .onChange(of: model.state) { _, _ in openRequestedDeck() }
        .onChange(of: studying) { _, now in
            // Before the owner refreshes the list, which marks the deck
            // studied last.
            if now == nil { model.sessionDidClose() }
            onStudyingChange(now != nil)
        }
        .sheet(item: $optionsDeck) { deck in
            if deck.isFiltered {
                FilteredDeckScreen(store: store, deckID: deck.id)
            } else {
                DeckOptionsScreen(store: store, deckID: deck.id)
            }
        }
        .studySession(of: $studying, store: store)
    }

    /// The `⋯` menu: every action of the deck list besides Sync and Add Note.
    private var optionsMenu: some View {
        Menu {
            Section {
                NewDeckButton()
                NewFilteredDeckButton()
            }
            Section {
                SharedDecksLink()
                ImportPackageButton()
                ExportPackageButton(store: store)
            }
            Section {
                TextImportButton()
                TextExportButton(store: store)
            }
        } label: {
            Label {
                Text("Deck List Options", bundle: .module)
            } icon: {
                Image(systemName: "ellipsis")
            }
        }
        .accessibilityIdentifier("deck-list-options")
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            DeckListPlaceholder()
        case .failed(let message):
            ContentUnavailableView {
                Label {
                    Text("Could Not Show Decks", bundle: .module)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
            } description: {
                Text(message)
            } actions: {
                Button {
                    Task { await model.refresh() }
                } label: {
                    Text("Try Again", bundle: .module)
                }
            }
        case .loaded where model.hasNoDecks:
            welcome { actions.pending = .create(inside: nil) }
        case .loaded:
            deckList
        }
    }

    private var deckList: some View {
        let currentDeckID = model.currentDeck?.id
        let summary = model.summary
        let countsUnderName = dynamicTypeSize.isAccessibilitySize
        return List {
            if !summary.isHidden {
                Section {
                    TodayStrip(summary: summary)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                }
            }
            Section {
                ForEach(model.rows) { item in
                    DeckRow(
                        item: item,
                        isCurrent: item.id == currentDeckID,
                        countsUnderName: countsUnderName,
                        study: study,
                        setExpanded: setExpanded
                    )
                    .deckActions(for: item.deck)
                    .deckRowBackground()
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 16))
                }
            } header: {
                if !countsUnderName {
                    DeckColumnHeaders()
                        .listRowInsets(EdgeInsets(top: 12, leading: 0, bottom: 6, trailing: 16))
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { headerPosition.frame = $0 }
                }
            }
        }
        .scrollContentBackground(.hidden)
        #if os(iOS)
        .listSectionSpacing(.compact)
        #endif
        .overlay(alignment: .top) {
            if !countsUnderName {
                PinnedColumnHeaders(position: headerPosition)
            }
        }
        .environment(\.deckRowOpacity, backgroundImage == nil ? nil : rowOpacity)
        .refreshable { await model.refresh() }
        .environment(model)
        .modifier(FloatingStudyButton(model: model, start: start))
    }

    private var deckBackground: some View {
        GeometryReader { geometry in
            if let backgroundImage {
                Image(decorative: backgroundImage, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                    .overlay(HayakiBackground(.grouped).opacity(backgroundDimming))
            } else {
                HayakiBackground(.grouped)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func openRequestedDeck() {
        guard let request = presentation, model.state == .loaded else { return }
        presentation = nil
        start(request)
    }

    /// Opens what the Study action, a deck link or a reminder asked for.
    private func start(_ request: DeckPresentation) {
        if request.action == .studyAll {
            if let deck = model.deckToStudy { study(deck) }
            return
        }
        guard let deckID = request.deckID, let deck = model.deck(deckID) else { return }
        switch request.action {
        case .options:
            optionsDeck = deck
        case .customStudy where !deck.isFiltered:
            model.select(deck.id)
            actions.pending = .customStudy(deck)
        case .study, .customStudy, .studyAll:
            study(deck)
        }
    }

    private func study(_ deck: DeckNode) {
        model.select(deck.id)
        studying = StudyDeck(id: deck.id, name: deck.name)
    }

    /// Expands or collapses a deck at once, then has the core remember it.
    private func setExpanded(_ expanded: Bool, _ deck: DeckNode) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            model.showCollapsed(!expanded, deck: deck.id)
        }
        Task { try? await model.setCollapsed(!expanded, deck: deck.id) }
    }
}

/// "New Learn Due" over the count columns, the headings of Anki's desktop
/// deck list. Each column is 44 pt wide, growing with the text size so the
/// localized headings fit. Hidden from VoiceOver: each row says its counts
/// in words.
private struct DeckColumnHeaders: View {
    @ScaledMetric(relativeTo: .body) private var columnWidth: CGFloat = 44

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            heading(Text("deck_column_new", bundle: .module, comment: "Deck list column heading over the new card counts. Anki's own heading (actions-new)."))
            heading(Text("deck_column_learn", bundle: .module, comment: "Deck list column heading over the learning card counts. Anki's own heading (decks-learn-header)."))
            heading(Text("deck_column_due", bundle: .module, comment: "Deck list column heading over the due review counts. Anki's own heading (decks-review-header)."))
        }
        .font(.footnote)
        .foregroundStyle(SemanticColor.tertiaryInk)
        .textCase(nil)
        .accessibilityHidden(true)
    }

    private func heading(_ text: Text) -> some View {
        text
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: columnWidth, alignment: .trailing)
    }
}

/// Where the column headers are in the list, in global coordinates.
@MainActor
@Observable
private final class ColumnHeaderPosition {
    var frame: CGRect = .zero
}

/// A copy of the column headers held at the top of the list once the real
/// ones scroll under the bar, so the columns stay labelled.
private struct PinnedColumnHeaders: View {
    let position: ColumnHeaderPosition
    @State private var top: CGRect = .zero
    @Environment(\.deckRowOpacity) private var rowOpacity

    private var isPinned: Bool {
        let header = position.frame
        return header.height > 0 && top.width > 0 && header.minY < top.minY
    }

    var body: some View {
        let headerFrame = position.frame
        return VStack(spacing: 0) {
            if isPinned {
                DeckColumnHeaders()
                    .frame(width: headerFrame.width, height: headerFrame.height)
                    .padding(.leading, max(headerFrame.minX - top.minX, 0))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                    .background {
                        if rowOpacity == nil {
                            HayakiBackground(.grouped)
                        } else {
                            Rectangle().fill(.bar)
                        }
                    }
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { top = $0 }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The shape of the deck list while the core loads it: the Today strip and a
/// few deck rows, as placeholder bars.
private struct DeckListPlaceholder: View {
    // Never shown: redaction draws these as bars of about this width.
    private static let names = ["Japanese Vocabulary", "Kanji", "Grammar", "Spanish", "Geography Capitals"]

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: "00 cards left · about 00 min")
                        .font(.body.weight(.semibold))
                    Capsule()
                        .fill(.quaternary)
                        .frame(height: 6)
                    Text(verbatim: "00 new  0 learning  00 due · 0 studied")
                        .font(.subheadline)
                }
                .padding(.vertical, 4)
                .listRowBackground(Color.clear)
            }
            ForEach(Self.names, id: \.self) { name in
                HStack {
                    Text(verbatim: name)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 12) {
                        ForEach(0..<3, id: \.self) { _ in
                            Text(verbatim: "00")
                                .frame(minWidth: 24, alignment: .trailing)
                        }
                    }
                }
                .frame(minHeight: 36)
            }
        }
        .scrollContentBackground(.hidden)
        .loadingPlaceholder()
    }
}

/// One deck in the list: a disclosure chevron for decks with children, the
/// name (up to two lines) and today's counts in three columns, or a neutral
/// check once the deck is done for today. Child decks are indented 16 pt
/// per level.
private struct DeckRow: View {
    let item: DeckRowItem
    let isCurrent: Bool
    /// At accessibility text sizes the counts move under the name.
    let countsUnderName: Bool
    let study: (DeckNode) -> Void
    let setExpanded: (Bool, DeckNode) -> Void
    @Environment(\.hayakiTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var columnWidth: CGFloat = 44

    private var deck: DeckNode { item.deck }
    private var hasChildren: Bool { !deck.children.isEmpty }
    private var isDone: Bool { deck.counts.isEmpty && deck.totalCards > 0 }

    var body: some View {
        HStack(spacing: 0) {
            leadingSlot
                .padding(.leading, CGFloat(item.depth) * 16)
            Button {
                study(deck)
            } label: {
                label
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: spokenLabel))
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
            .accessibilityHint(Text("Studies this deck.", bundle: .module))
        }
    }

    /// 44 pt wide: the disclosure chevron, the current deck's bookmark when
    /// it has no children, or nothing.
    @ViewBuilder
    private var leadingSlot: some View {
        if hasChildren {
            Button {
                setExpanded(deck.isCollapsed, deck)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(SemanticColor.tertiaryInk)
                    .rotationEffect(.degrees(deck.isCollapsed ? 0 : 90))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: deck.isCollapsed)
                    .frame(width: 24, height: 24)
                    .frame(width: 44)
                    .frame(maxHeight: .infinity)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .frame(minHeight: 44)
            .accessibilityLabel(deck.isCollapsed
                ? Text("Expand \(deck.name)", bundle: .module)
                : Text("Collapse \(deck.name)", bundle: .module))
            .accessibilityIdentifier("deck-disclosure-\(deck.name)")
        } else if isCurrent {
            bookmark
                .frame(width: 44)
        } else {
            Color.clear
                .frame(width: 44, height: 1)
        }
    }

    private var bookmark: some View {
        Image(systemName: "bookmark.fill")
            .font(.footnote)
            .foregroundStyle(theme.accent)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var label: some View {
        if countsUnderName {
            VStack(alignment: .leading, spacing: 6) {
                name
                trailing
            }
            .padding(.vertical, 8)
        } else {
            HStack(spacing: 8) {
                name
                    .frame(maxWidth: .infinity, alignment: .leading)
                trailing
                    .fixedSize()
            }
            .padding(.vertical, 6)
        }
    }

    private var name: some View {
        HStack(spacing: 6) {
            Text(verbatim: deck.name)
                .font(.body.weight(isCurrent ? .semibold : .regular))
                .foregroundStyle(.primary)
                .lineLimit(countsUnderName ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
            if deck.isFiltered {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(SemanticColor.secondaryInk)
            }
            // A parent's leading slot holds its chevron, so its bookmark
            // follows the name.
            if isCurrent, hasChildren {
                bookmark
            }
        }
    }

    @ViewBuilder
    private var trailing: some View {
        if isDone {
            HStack(spacing: 6) {
                Image(systemName: "checkmark")
                    .font(.subheadline.weight(.semibold))
                Text("Done", bundle: .module, comment: "In place of the counts of a deck with nothing left today.")
                    .font(.subheadline)
            }
            .foregroundStyle(SemanticColor.secondaryInk)
        } else if countsUnderName {
            // No column headings at this size: each count carries its word.
            WrappingRow(spacing: 12, lineSpacing: 2) {
                inlineCount(deck.counts.new, signal: .new, word: Text("deck_column_new", bundle: .module))
                inlineCount(deck.counts.learning, signal: .learning, word: Text("deck_column_learn", bundle: .module))
                inlineCount(deck.counts.due, signal: .due, word: Text("deck_column_due", bundle: .module))
            }
        } else {
            HStack(spacing: 0) {
                column(deck.counts.new, signal: .new)
                column(deck.counts.learning, signal: .learning)
                column(deck.counts.due, signal: .due)
            }
        }
    }

    /// A count in its signal colour, or "0" in the lowest text tone so the
    /// column stays readable.
    private func column(_ value: Int, signal: SemanticColor) -> some View {
        Text(value, format: .number)
            .font(.body)
            .hayakiNumeric()
            .contentTransition(.numericText())
            .foregroundStyle(value == 0 ? SemanticColor.tertiaryInk : signal.color)
            .lineLimit(1)
            .frame(minWidth: columnWidth, alignment: .trailing)
    }

    private func inlineCount(_ value: Int, signal: SemanticColor, word: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value, format: .number)
                .hayakiNumeric()
                .foregroundStyle(value == 0 ? SemanticColor.tertiaryInk : signal.color)
            word
                .foregroundStyle(SemanticColor.secondaryInk)
        }
        .font(.body)
        .fixedSize()
    }

    /// "Japanese, current Deck, 2 new, 1 learning, 3 due".
    private var spokenLabel: String {
        var parts = [deck.name]
        if isCurrent {
            parts.append(String(localized: "current Deck", bundle: .module, comment: "VoiceOver, after the name of the current deck in the deck list."))
        }
        if deck.isFiltered {
            parts.append(String(localized: "Filtered Deck", bundle: .module, comment: "VoiceOver label of the funnel glyph after a filtered deck's name in the deck list."))
        }
        if isDone {
            parts.append(String(localized: "done for today", bundle: .module, comment: "VoiceOver, after the name of a deck with nothing left today."))
        } else {
            let counts = deck.counts
            parts.append(String(
                localized: "\(counts.new) new, \(counts.learning) learning, \(counts.due) due", bundle: .module
            ))
        }
        return parts.joined(separator: ", ")
    }
}

public extension DeckListScreen where SyncControl == EmptyView, Welcome == EmptyView {
    init(
        model: DeckListModel,
        profileID: UUID? = nil,
        presentation: Binding<DeckPresentation?> = .constant(nil)
    ) {
        self.init(model: model, profileID: profileID, presentation: presentation) { EmptyView() } welcome: { _ in EmptyView() }
    }
}

extension EnvironmentValues {
    /// How solid deck rows are over the learner's background image, or nil
    /// with no image.
    @Entry var deckRowOpacity: Double?
}

/// Rows the background image shows through, when one is chosen.
private struct DeckRowBackground: ViewModifier {
    @Environment(\.deckRowOpacity) private var opacity

    func body(content: Content) -> some View {
        if let opacity {
            content.listRowBackground(DeckRowSurface(opacity: opacity))
        } else {
            content
        }
    }
}

extension View {
    fileprivate func deckRowBackground() -> some View {
        modifier(DeckRowBackground())
    }
}
