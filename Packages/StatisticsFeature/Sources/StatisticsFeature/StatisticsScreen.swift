import CollectionStore
import HayakiAppearance
import SwiftUI

/// Native statistics for every deck, one deck or an Anki search: what they
/// cover, today, then the charts and the period they look back on.
public struct StatisticsScreen: View {
    @State private var model: StatisticsModel
    @State private var draftSearch = ""
    @FocusState private var searchFocused: Bool
    @State private var appliedSearch = ""
    @State private var report: StatisticsPDF?
    @State private var exportingReport = false
    @State private var reportError: String?
    @Environment(\.locale) private var locale
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private var isWide: Bool { horizontalSizeClass == .regular }
    #else
    private let isWide = true
    #endif
    @Environment(\.hayakiTheme) private var theme

    public init(store: CollectionStore) {
        _model = State(initialValue: StatisticsModel(store: store))
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    errorBanners
                    scopeChip
                    if case .search = model.scope {
                        searchField
                    }
                    switch model.state {
                    case .loading:
                        StatisticsPlaceholder()
                    case .failed(let message):
                        failure(message)
                    case .loaded:
                        if let graphs = model.graphs {
                            charts(graphs)
                        }
                    }
                }
                .padding(.vertical, 8)
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            // Cards scrolling under the tab bar fade out instead of showing through it.
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .hayakiBackground(.grouped)
            .navigationTitle(StatisticsSection.title)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            if let graphs = exportableGraphs { exportPDF(graphs) }
                        } label: {
                            Label {
                                Text("Export Statistics PDF", bundle: .module)
                            } icon: {
                                Image(systemName: "square.and.arrow.up")
                            }
                        }
                        .disabled(exportableGraphs == nil)
                    } label: {
                        Label {
                            Text("Statistics Options", bundle: .module)
                        } icon: {
                            Image(systemName: "ellipsis")
                        }
                    }
                    .accessibilityIdentifier("statistics-options")
                }
            }
            .refreshable { await model.refresh() }
        }
        .fileExporter(
            isPresented: $exportingReport, document: report, contentTypes: [.pdf],
            defaultFilename: String(localized: "Hayaki Statistics", bundle: .module)
        ) { result in
            if case .failure(let error) = result { reportError = error.localizedDescription }
            report = nil
        } onCancellation: {
            report = nil
        }
        .task(id: model.selection) { await model.run() }
    }

    /// Problems that leave the statistics usable, above everything else.
    @ViewBuilder
    private var errorBanners: some View {
        if let reportError {
            InlineErrorBanner(title: Text("Could Not Export Statistics", bundle: .module), message: reportError) {
                self.reportError = nil
            }
        }
        if let preferenceError = model.preferenceError {
            InlineErrorBanner(title: Text("Could Not Save Statistics Preference", bundle: .module), message: preferenceError) {
                model.preferenceError = nil
            }
        }
    }

    /// The graphs a PDF can be made from: loaded, and for the current selection.
    private var exportableGraphs: StatisticsGraphs? {
        guard case .loaded = model.state, model.loadedSelection == model.selection else { return nil }
        return model.graphs
    }

    private func exportPDF(_ graphs: StatisticsGraphs) {
        let scope: Text
        switch model.scope {
        case .collection:
            scope = Text("All Decks", bundle: .module)
        case .deck(let id):
            scope = Text(verbatim: model.decks.first { $0.id == id }?.displayName ?? "")
        case .search(let query):
            scope = Text(verbatim: query)
        }
        do {
            report = try StatisticsPDF.make(graphs: graphs, preferences: model.preferences, scope: scope, locale: locale)
            exportingReport = true
        } catch {
            reportError = error.localizedDescription
        }
    }

    /// What the statistics cover, and the menu that changes it: every deck,
    /// one deck, or a search.
    private var scopeChip: some View {
        Menu {
            Picker(selection: $model.scope) {
                Text("All Decks", bundle: .module)
                    .tag(StatisticsScope.collection)
                Text("Custom Search", bundle: .module).tag(StatisticsScope.search(appliedSearch))
                ForEach(model.decks) { deck in
                    Text(deck.displayName).tag(StatisticsScope.deck(id: deck.id))
                }
            } label: {
                Text("Deck or Search", bundle: .module, comment: "Statistics: chooses which cards the statistics cover.")
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 4) {
                scopeName
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(SemanticColor.secondaryInk)
            }
            .font(.subheadline)
            .foregroundStyle(.primary)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(theme.surface, in: .capsule)
            .overlay { Capsule().strokeBorder(.separator, lineWidth: 0.5) }
            // 44 points to tap.
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Deck or Search", bundle: .module))
        .accessibilityValue(scopeName)
        .accessibilityIdentifier("statistics-scope")
    }

    private var scopeName: Text {
        switch model.scope {
        case .collection:
            Text("All Decks", bundle: .module)
        case .deck(let id):
            Text(verbatim: model.decks.first { $0.id == id }?.displayName ?? "")
        case .search(let query):
            query.isEmpty ? Text("Custom Search", bundle: .module) : Text(verbatim: query)
        }
    }

    private var periodPicker: some View {
        Picker(selection: $model.period) {
            ForEach(StatisticsPeriod.allCases, id: \.self) { period in
                Text(period.title).tag(period)
            }
        } label: {
            Text("Period", bundle: .module, comment: "Statistics: how far back the charts look.")
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("statistics-period")
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(SemanticColor.secondaryInk)
                .accessibilityHidden(true)
            TextField(text: $draftSearch, prompt: Text("Anki search expression", bundle: .module)) {
                Text("Search", bundle: .module)
            }
            .focused($searchFocused)
            // Ready to type when "Custom Search" was just chosen.
            .onAppear { searchFocused = appliedSearch.isEmpty }
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            #endif
            .onSubmit(applySearch)
            .accessibilityIdentifier("statistics-search")
            Button(action: applySearch) {
                Text("Apply Search", bundle: .module)
            }
            .buttonStyle(.borderless)
            // The accent alone never marks a control: in dark mode it reads like ink.
            .fontWeight(.semibold)
        }
        .padding(12)
        .background(theme.surface, in: .rect(cornerRadius: 20, style: .continuous))
    }

    private func applySearch() {
        appliedSearch = model.chooseSearch(draftSearch)
        draftSearch = appliedSearch
    }

    private func failure(_ message: String) -> some View {
        ContentUnavailableView {
            Label {
                Text("Could Not Show Statistics", bundle: .module)
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
        } description: {
            Text(message)
                .foregroundStyle(SemanticColor.secondaryInk)
        } actions: {
            Button {
                Task { await model.refresh() }
            } label: {
                Text("Try Again", bundle: .module)
            }
        }
    }

    @ViewBuilder
    private func charts(_ graphs: StatisticsGraphs) -> some View {
        let today = graphs.today
        let cardCounts = graphs.cardCounts(separateInactive: model.preferences.separateInactive)
        if today.isEmpty && cardCounts.isEmpty && graphs.reviewDays.isEmpty && graphs.ratings.isEmpty {
            // An earlier period may still have reviews, of cards since deleted.
            periodPicker
            ContentUnavailableView {
                Label {
                    Text("No Statistics Yet", bundle: .module)
                } icon: {
                    Image(systemName: StatisticsSection.systemImage)
                }
            } description: {
                Group {
                    switch model.scope {
                    case .collection:
                        Text("Add cards and study them to see statistics here.", bundle: .module)
                    case .deck:
                        Text("This deck has no cards and no reviews yet.", bundle: .module)
                    case .search:
                        Text("No cards or reviews match this search.", bundle: .module)
                    }
                }
                .foregroundStyle(SemanticColor.secondaryInk)
            }
        } else {
            TodayOverview(graphs: graphs, tilesPerRow: isWide ? 4 : 2)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 16, pinnedViews: .sectionHeaders) {
                Section {
                    ForEach(sections: graphCards(graphs, cardCounts: cardCounts)) { section in
                        StatisticsCard(section: section)
                            .frame(maxHeight: .infinity, alignment: .top)
                    }
                } header: {
                    // Stays in reach while the cards it applies to scroll under it.
                    periodPicker
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background { HayakiBackground(.grouped).padding(.horizontal, -16) }
                }
            }
        }
    }

    @ViewBuilder
    private func graphCards(_ graphs: StatisticsGraphs, cardCounts: CardCounts) -> some View {
        ForecastSection(graphs: graphs, includeBacklog: preference(\.includeBacklog, StatisticsPreferences.Change.includeBacklog))
        CalendarSection(graphs: graphs, firstWeekday: model.preferences.firstWeekday)
        ReviewHistorySection(graphs: graphs)
        CardCountsSection(counts: cardCounts, separateInactive: preference(\.separateInactive, StatisticsPreferences.Change.separateInactive))
        ForEach(graphs.distributions, id: \.kind) { distribution in
            DistributionSection(data: distribution)
        }
        TrueRetentionSection(retention: graphs.trueRetention)
        HourlySection(graphs: graphs)
        RatingsSection(graphs: graphs)
        AddedSection(graphs: graphs)
    }

    /// One column of cards on iPhone, two on iPad.
    private var columns: [GridItem] {
        let count = isWide ? 2 : 1
        return Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: count)
    }

    private func preference<Value>(
        _ keyPath: KeyPath<StatisticsPreferences, Value>,
        _ change: @escaping (Value) -> StatisticsPreferences.Change
    ) -> Binding<Value> {
        Binding {
            model.preferences[keyPath: keyPath]
        } set: { value in
            let update = change(value)
            Task { await model.setPreference(update) }
        }
    }
}

/// The shape of the statistics while the core computes them: a few titled
/// chart sections, as placeholder bars and blocks.
private struct StatisticsPlaceholder: View {
    private static let chartHeights: [CGFloat] = [72, 180, 140]
    @Environment(\.hayakiTheme) private var theme

    var body: some View {
        ForEach(Self.chartHeights.indices, id: \.self) { index in
            VStack(alignment: .leading, spacing: 12) {
                // Never shown: redaction draws these as bars.
                Text(verbatim: "Statistics section title")
                    .font(.headline)
                Text(verbatim: "A short summary of the chart")
                    .font(.footnote)
                    .foregroundStyle(SemanticColor.secondaryInk)
                RoundedRectangle(cornerRadius: 8)
                    .fill(.quaternary)
                    .frame(height: Self.chartHeights[index])
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface, in: .rect(cornerRadius: 20, style: .continuous))
            .loadingPlaceholder()
            // VoiceOver hears one "in progress" element, not three.
            .accessibilityHidden(index > 0)
        }
    }
}
