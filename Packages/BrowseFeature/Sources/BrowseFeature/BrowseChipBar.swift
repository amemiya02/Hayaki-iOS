import HayakiAppearance
import SwiftUI

/// Under the search field: Cards | Notes and Deck ▾, then one-tap filters that
/// write their Anki search terms into the field. The row scrolls sideways, so
/// at large text sizes every chip stays reachable. Below it, always in sight,
/// how many rows were found and the order they are in.
struct BrowseChipBar: View {
    let model: CardBrowserModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Room for 100,000 cards beside the longest order in any of the app's
    /// languages, 253 points at the default text size.
    @ScaledMetric(relativeTo: .footnote) private var oneLineWidth = 255.0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    modeToggle
                    deckMenu
                    ForEach(BrowseChip.allCases, id: \.self) { chip in
                        BrowseFilterChip(isSelected: model.isActive(chip)) {
                            Task { await model.toggle(chip) }
                        } label: {
                            chip.title
                        }
                        .accessibilityHint(model.isActive(chip)
                            ? Text("Removes \(chip.term) from the search", bundle: .module)
                            : Text("Adds \(chip.term) to the search", bundle: .module))
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            // One line or two by the room there is, not by what they say: the
            // list would jump once the rows are read or the order changes.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    // Without it the order is cut at half the width, though there is room.
                    resultCount.layoutPriority(1)
                    Spacer(minLength: 0)
                    sortMenu
                }
                .frame(idealWidth: oneLineWidth, maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 0) {
                    resultCount
                    sortMenu
                }
            }
            .font(.footnote)
            .foregroundStyle(SemanticColor.secondaryInk)
            .padding(.horizontal, 20)
        }
        .padding(.top, 4)
    }

    /// Hidden while the rows are read, with its place kept, so that the list
    /// does not jump.
    private var resultCount: some View {
        Group {
            switch model.mode {
            case .cards: Text("\(model.rowIDs.count) Cards", bundle: .module)
            case .notes: Text("\(model.rowIDs.count) Notes", bundle: .module)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .opacity(model.state == .loaded ? 1 : 0)
        .accessibilityHidden(model.state != .loaded)
    }

    @ViewBuilder
    private var modeToggle: some View {
        if dynamicTypeSize.isAccessibilitySize {
            // A segmented control keeps its small text, so here the choice is
            // a menu chip, like Deck.
            Menu {
                modePicker.pickerStyle(.inline)
            } label: {
                BrowseChipLabel(isSelected: false, showsMenuIndicator: true) { modeName }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Browse Mode", bundle: .module))
            .accessibilityValue(modeName)
            .accessibilityIdentifier("browse-mode")
        } else {
            modePicker
                .pickerStyle(.segmented)
                .fixedSize()
                .frame(minHeight: 44)
                .accessibilityIdentifier("browse-mode")
        }
    }

    private var modePicker: some View {
        Picker(selection: Binding {
            model.mode
        } set: { mode in
            Task { await model.setMode(mode) }
        }) {
            Text("Cards", bundle: .module).tag(CardBrowserModel.Mode.cards)
            Text("Notes", bundle: .module).tag(CardBrowserModel.Mode.notes)
        } label: {
            Text("Browse Mode", bundle: .module)
        }
    }

    private var modeName: Text {
        switch model.mode {
        case .cards: Text("Cards", bundle: .module)
        case .notes: Text("Notes", bundle: .module)
        }
    }

    private var deckMenu: some View {
        let chosen = model.chosenDeck
        return Menu {
            Picker(selection: Binding {
                chosen
            } set: { name in
                Task { await model.chooseDeck(name) }
            }) {
                Text("All Decks", bundle: .module).tag(String?.none)
                ForEach(model.choices.decks, id: \.self) { name in
                    Text(verbatim: name).tag(String?.some(name))
                }
            } label: {
                Text("Deck", bundle: .module)
            }
            .pickerStyle(.inline)
        } label: {
            BrowseChipLabel(isSelected: chosen != nil, showsMenuIndicator: true) {
                if let chosen {
                    Text(verbatim: model.deckNames[chosen] ?? chosen)
                } else {
                    Text("Deck", bundle: .module)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Deck", bundle: .module))
        .accessibilityValue(chosen.map { Text(verbatim: $0) } ?? Text("All Decks", bundle: .module))
        .accessibilityAddTraits(chosen != nil ? .isSelected : [])
    }

    /// The column the rows are sorted by, and an arrow for the direction.
    private var sortMenu: some View {
        let column = model.sortColumns.first { $0.id == model.sort.column }?.label ?? ""
        return Menu {
            SortMenuContent(model: model)
        } label: {
            HStack(spacing: 4) {
                // Empty text would be lower than a line of large text.
                Text(verbatim: column.isEmpty ? " " : column).lineLimit(1)
                Image(systemName: model.sort.reverse ? "arrow.down" : "arrow.up").imageScale(.small)
            }
            .fontWeight(.semibold)
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .opacity(model.sortColumns.isEmpty ? 0 : 1)
        .disabled(model.sortColumns.isEmpty)
        .accessibilityLabel(Text("Sort", bundle: .module))
        .accessibilityValue(model.sort.reverse
            ? Text("\(column), Descending", bundle: .module)
            : Text("\(column), Ascending", bundle: .module))
    }
}

/// The sort order: the column, then ascending or descending.
struct SortMenuContent: View {
    let model: CardBrowserModel

    var body: some View {
        // The column list is long, so it is a submenu showing the current
        // column; the direction stays one tap away.
        Picker(selection: column) {
            ForEach(model.sortColumns) { column in
                Text(column.label).tag(column.id)
            }
        } label: {
            Text("Sort By", bundle: .module)
        }
        .pickerStyle(.menu)
        Picker(selection: reverse) {
            Text("Ascending", bundle: .module).tag(false)
            Text("Descending", bundle: .module).tag(true)
        } label: {
            Text("Order", bundle: .module)
        }
    }

    private var column: Binding<String> {
        Binding {
            model.sort.column
        } set: { id in
            guard let column = model.sortColumns.first(where: { $0.id == id }) else { return }
            Task { await model.sortBy(column) }
        }
    }

    private var reverse: Binding<Bool> {
        Binding {
            model.sort.reverse
        } set: { reverse in
            var sort = model.sort
            sort.reverse = reverse
            Task { await model.setSort(sort) }
        }
    }
}

/// A filter chip: a capsule that toggles. When on it takes the theme's soft
/// accent, a checkmark and semibold text, so the accent is never the only
/// sign that it is on.
struct BrowseFilterChip<Label: View>: View {
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: action) {
            BrowseChipLabel(isSelected: isSelected, showsMenuIndicator: false) { label }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct BrowseChipLabel<Content: View>: View {
    let isSelected: Bool
    let showsMenuIndicator: Bool
    @ViewBuilder let content: Content
    @Environment(\.hayakiTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: 4) {
            if isSelected {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
            content
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 220)
            if showsMenuIndicator {
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isSelected ? theme.onAccentSoft : SemanticColor.secondaryInk)
                    .accessibilityHidden(true)
            }
        }
        .font(.subheadline)
        .fontWeight(isSelected ? .semibold : .regular)
        .foregroundStyle(isSelected ? theme.onAccentSoft : Color.primary)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background {
            Capsule().fill(isSelected ? theme.accentSoft : theme.surface)
        }
        .overlay {
            Capsule().strokeBorder(Color.secondary.opacity(isSelected ? 0 : 0.35), lineWidth: 0.5)
        }
        .opacity(isEnabled ? 1 : 0.5)
        // A 44-point target around the smaller capsule.
        .padding(.vertical, 4)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}

extension BrowseChip {
    var title: Text {
        switch self {
        case .dueToday: Text("Due today", bundle: .module, comment: "Browse filter chip: the cards due today, is:due.")
        case .new: Text("New", bundle: .module)
        case .learning: Text("Learning", bundle: .module)
        case .flagged: Text("Flagged", bundle: .module, comment: "Browse filter chip: cards with any Flag, -flag:0.")
        case .suspended: Text("Suspended", bundle: .module)
        case .addedToday: Text("Added today", bundle: .module, comment: "Browse filter chip: cards added today, added:1.")
        }
    }
}
