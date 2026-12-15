import HayakiAppearance
import SwiftUI

/// Under the search field: Cards | Notes, then one-tap filters that write
/// their Anki search terms into the field, then Deck ▾ and Sort ▾. The row
/// scrolls sideways, so at large text sizes every chip stays reachable.
struct BrowseChipBar: View {
    let model: CardBrowserModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    modeToggle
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
                    deckMenu
                    sortMenu
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            if model.state == .loaded {
                resultCount
                    .font(.footnote)
                    .foregroundStyle(SemanticColor.secondaryInk)
                    .monospacedDigit()
                    .padding(.horizontal, 20)
            }
        }
        .padding(.vertical, 4)
    }

    private var resultCount: Text {
        switch model.mode {
        case .cards: Text("\(model.rowIDs.count) Cards", bundle: .module)
        case .notes: Text("\(model.rowIDs.count) Notes", bundle: .module)
        }
    }

    @ViewBuilder
    private var modeToggle: some View {
        if dynamicTypeSize.isAccessibilitySize {
            // A segmented control keeps its small text, so here the choice is
            // a menu chip, like Deck and Sort.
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
                    Text(verbatim: chosen)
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

    private var sortMenu: some View {
        Menu {
            SortMenuContent(model: model)
        } label: {
            BrowseChipLabel(isSelected: false, showsMenuIndicator: true) {
                Text("Sort", bundle: .module)
            }
        }
        .buttonStyle(.plain)
        .disabled(model.sortColumns.isEmpty)
        .accessibilityValue(sortValue)
    }

    private var sortValue: Text {
        let column = model.sortColumns.first { $0.id == model.sort.column }?.label ?? ""
        return model.sort.reverse
            ? Text("\(column), Descending", bundle: .module)
            : Text("\(column), Ascending", bundle: .module)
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
