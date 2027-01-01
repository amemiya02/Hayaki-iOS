import HayakiAppearance
import SwiftUI

/// The actions on the selected cards, in a bar at the bottom while the learner
/// selects: the four frequent ones, then a menu with the rest. The tab bar
/// stays below it, because the sync strip there has Cancel and Retry.
struct BulkActionBar<More: View>: ToolbarContent {
    let model: CardBrowserModel
    let onMove: () -> Void
    let onDelete: () -> Void
    @ViewBuilder let more: More

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: Self.placement) {
            SuspendSelectionButton(model: model)
                .disabled(isDisabled)
            FlagMenu(model: model) { flag in
                Task { await model.perform(.flag(flag)) }
            }
            .disabled(isDisabled)
            Button(action: onMove) {
                Label {
                    Text("Move to Deck…", bundle: .module)
                } icon: {
                    Image(systemName: "folder")
                }
            }
            .disabled(isDisabled)
        }
        ToolbarSpacer(.flexible, placement: Self.placement)
        ToolbarItem(placement: Self.placement) {
            Button(role: .destructive, action: onDelete) {
                Label {
                    Text("Delete…", bundle: .module)
                } icon: {
                    Image(systemName: "trash")
                }
            }
            .disabled(isDisabled)
        }
        ToolbarSpacer(.flexible, placement: Self.placement)
        ToolbarItem(placement: Self.placement) {
            more.disabled(isDisabled)
        }
    }

    private var isDisabled: Bool { model.selection.isEmpty || model.isPerformingAction }

    private static var placement: ToolbarItemPlacement {
        #if os(iOS)
        .bottomBar
        #else
        .automatic
        #endif
    }
}

private struct SuspendSelectionButton: View {
    let model: CardBrowserModel

    var body: some View {
        let action = model.selectionSuspendAction
        Button {
            Task { await model.perform(action) }
        } label: {
            SuspendLabel(action: action)
        }
    }
}

/// The name and symbol of a Suspend command: `.suspend`, `.unsuspend`, or
/// `.toggleSuspend` when it is not known which of the two it will be.
private struct SuspendLabel: View {
    let action: BulkAction

    var body: some View {
        Label {
            switch action {
            case .suspend: Text("Suspend", bundle: .module)
            case .unsuspend: Text("Unsuspend", bundle: .module)
            default: Text("Toggle Suspend", bundle: .module)
            }
        } icon: {
            Image(systemName: action == .unsuspend ? "play.circle" : "pause.circle")
        }
    }
}

/// The seven Flags and No Flag. The Flag chosen last is the one a row's swipe
/// offers.
private struct FlagMenu: View {
    let model: CardBrowserModel
    let onChoose: (CardRow.Flag?) -> Void
    @AppStorage(CardRow.Flag.lastChosenKey) private var lastFlag = CardRow.Flag.red

    var body: some View {
        Menu {
            ForEach(CardRow.Flag.allCases, id: \.self) { flag in
                Button {
                    lastFlag = flag
                    onChoose(flag)
                } label: {
                    Label {
                        model.flagName(flag)
                    } icon: {
                        Image(systemName: "flag.fill")
                    }
                }
            }
            Divider()
            Button {
                onChoose(nil)
            } label: {
                Label {
                    Text("No Flag", bundle: .module)
                } icon: {
                    Image(systemName: "flag.slash")
                }
            }
        } label: {
            Label {
                Text("Flag", bundle: .module)
            } icon: {
                Image(systemName: "flag")
            }
        }
    }
}

/// The commands of one row: its context menu, and swipes to flag, suspend and
/// delete. It reads the row here, so that the list is not drawn again when
/// rows arrive.
struct CardRowActions<Commands: View>: ViewModifier {
    let model: CardBrowserModel
    let rowID: Int64
    /// What the row is. A menu can stay open while Browse changes its mode.
    let mode: CardBrowserModel.Mode
    let onDelete: () -> Void
    /// The menu's first commands, which open something.
    @ViewBuilder let commands: Commands
    @AppStorage(CardRow.Flag.lastChosenKey) private var lastFlag = CardRow.Flag.red

    func body(content: Content) -> some View {
        content
            .contextMenu {
                commands
                Divider()
                FlagMenu(model: model) { perform(.flag($0)) }
                suspendButton
                Divider()
                Button(role: .destructive, action: onDelete) {
                    deleteLabel
                }
            }
            // No full swipes: one careless swipe must not change a card.
            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                // A list of notes shows no Flags.
                if mode == .cards { flagButton }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                // Not a destructive role: the row stays until the learner
                // confirms the deletion.
                Button(action: onDelete) {
                    deleteLabel
                }
                .tint(.red)
                suspendButton
            }
    }

    /// Named and coloured, so the learner sees which Flag it sets.
    private var flagButton: some View {
        let flag = model.row(for: rowID)?.flag == lastFlag ? nil : lastFlag
        return Button {
            perform(.flag(flag))
        } label: {
            if let flag { model.flagTitle(flag) } else { Text("No Flag", bundle: .module) }
        }
        .tint(flag?.swipeTint)
    }

    private var suspendButton: some View {
        let action: BulkAction = model.row(for: rowID)?.isSuspended == true ? .unsuspend : .suspend
        return Button {
            perform(action)
        } label: {
            SuspendLabel(action: action)
        }
    }

    private var deleteLabel: some View {
        Label {
            Text("Delete…", bundle: .module)
        } icon: {
            Image(systemName: "trash")
        }
    }

    private func perform(_ action: BulkAction) {
        Task { await model.perform(action, on: [rowID], listedIn: mode) }
    }
}

/// The less frequent actions on the selected cards.
struct BulkActionMenu: View {
    let model: CardBrowserModel
    @Binding var prompt: BrowserActionPrompt?
    let onEdit: () -> Void
    let onInfo: () -> Void
    let onPreview: () -> Void
    let onExport: (Bool) -> Void
    let onChangeNoteType: () -> Void

    var body: some View {
        Menu {
            BrowserUndoMenuAction(model: model)
            Button { prompt = .tags } label: {
                Label { Text("Edit Tags", bundle: .module) } icon: { Image(systemName: "tag") }
            }
            Button(action: onEdit) {
                Label { Text("Edit Note", bundle: .module) } icon: { Image(systemName: "square.and.pencil") }
            }
            .disabled(model.selection.count != 1)
            Button(action: onPreview) {
                Label { Text("Preview", bundle: .module) } icon: { Image(systemName: "eye") }
            }
            Button(action: onInfo) {
                Label { Text("Card Info", bundle: .module) } icon: { Image(systemName: "info.circle") }
            }
            Button { perform(.toggleMark) } label: {
                Label { Text("Toggle Mark", bundle: .module) } icon: { Image(systemName: "star") }
            }
            Button(action: onChangeNoteType) {
                Label { Text("Change Note Type…", bundle: .module) } icon: { Image(systemName: "arrow.left.arrow.right") }
            }
            Button { prompt = .replace } label: {
                Label { Text("Find and Replace", bundle: .module) } icon: { Image(systemName: "text.magnifyingglass") }
            }
            Menu {
                Button { onExport(true) } label: { Text("Deck Package", bundle: .module) }
                Button { onExport(false) } label: { Text("Text File", bundle: .module) }
            } label: {
                Label { Text("Export Selection", bundle: .module) } icon: { Image(systemName: "square.and.arrow.up") }
            }
            Divider()
            Button { prompt = .dueDate } label: { BrowserActionPrompt.dueDate.title }
            Button { prompt = .reposition } label: { BrowserActionPrompt.reposition.title }
            Button { prompt = .grade } label: { BrowserActionPrompt.grade.title }
            Button { prompt = .reset } label: { BrowserActionPrompt.reset.title }
            Button { perform(.toggleBury) } label: {
                Label { Text("Toggle Bury", bundle: .module) } icon: { Image(systemName: "moon.zzz") }
            }
        } label: {
            Label {
                Text("Actions", bundle: .module)
            } icon: {
                Image(systemName: "ellipsis")
            }
        }
    }

    private func perform(_ action: BulkAction) {
        Task { await model.perform(action) }
    }
}

/// Lets the learner pick the deck to move the selected cards to.
struct MoveCardsSheet: View {
    let model: CardBrowserModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(model.choices.moveDestinations) { deck in
                Button {
                    dismiss()
                    Task { await model.perform(.move(toDeck: deck.id)) }
                } label: {
                    let parts = deck.name.components(separatedBy: "::")
                    Text(verbatim: parts.last ?? deck.name)
                        .padding(.leading, CGFloat(parts.count - 1) * 20)
                        // Indentation is not spoken: name the decks it sits
                        // in too.
                        .accessibilityLabel(Text(verbatim: parts.joined(separator: ", ")))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(.primary)
            }
            .hayakiScrollBackground()
            .navigationTitle(model.mode == .cards
                ? Text("Move \(model.selection.count) Cards", bundle: .module)
                : Text("Move \(model.selection.count) Notes", bundle: .module))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        dismiss()
                    } label: {
                        Text("Cancel", bundle: .module)
                    }
                }
            }
        }
    }
}

/// The message after a bulk action, with a button that undoes it.
struct UndoBanner: View {
    let model: CardBrowserModel
    let completed: CompletedAction

    var body: some View {
        HStack(spacing: 12) {
            message
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                Task { await model.undoLastAction() }
            } label: {
                Text("Undo", bundle: .module)
                    .bold()
            }
            .keyboardShortcut("z", modifiers: .command)
            Button {
                model.dismissCompletedAction()
            } label: {
                Label {
                    Text("Dismiss", bundle: .module)
                } icon: {
                    Image(systemName: "xmark")
                }
                .labelStyle(.iconOnly)
            }
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var message: Text {
        let count = completed.cardCount
        return switch completed.action {
        case .suspend: Text("Suspended \(count) cards", bundle: .module)
        case .unsuspend: Text("Unsuspended \(count) cards", bundle: .module)
        case .flag(nil): Text("Removed the flag from \(count) cards", bundle: .module)
        case .flag: Text("Flagged \(count) cards", bundle: .module)
        case .move: Text("Moved \(count) cards", bundle: .module)
        case .delete: Text("Deleted \(count) cards", bundle: .module)
        default: Text(verbatim: completed.undoName)
        }
    }
}

struct BrowserUndoMenuAction: View {
    let model: CardBrowserModel

    var body: some View {
        if let action = model.availableUndo {
            Button {
                Task { await model.undoCurrentAction() }
            } label: {
                Text("Undo \(action.name)", bundle: .module)
            }
            .disabled(model.isPerformingAction)
            Divider()
        }
    }
}
