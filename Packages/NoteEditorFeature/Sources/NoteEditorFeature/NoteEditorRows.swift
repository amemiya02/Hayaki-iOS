import HayakiAppearance
import SwiftUI

/// The two choices a note starts with, as chips: its note type and its deck.
/// They sit side by side while both fit, and stack otherwise. At the
/// accessibility text sizes each takes the full width.
struct NoteDestinationChips: View {
    let model: NoteEditorModel
    let notetypeSelection: Binding<Int64>
    let deckSelection: Binding<Int64>
    let changeNoteType: () -> Void
    /// Starts an image occlusion note from a photo, or from a file if true.
    let startOcclusion: ((_ fromFiles: Bool) -> Void)?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 0) { chips }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { chips }
                    VStack(alignment: .leading, spacing: 0) { chips }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var chips: some View {
        if model.isEditing {
            if let name = model.notetypeName {
                // Changing the note type of a saved note maps its fields, so
                // it has a screen of its own.
                Button(action: changeNoteType) {
                    NoteChipLabel(title: Text("Note Type", bundle: .module), value: name, showsMenuIndicator: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("change-editor-note-type")
            }
            if let name = model.deckName {
                NoteChipLabel(title: Text("Deck", bundle: .module), value: name, showsMenuIndicator: false)
            }
        } else {
            notetypeMenu
            deckMenu
        }
    }

    private var notetypeMenu: some View {
        Menu {
            Picker(selection: notetypeSelection) {
                if model.isImageOcclusion, let name = model.notetypeName {
                    Text(name).tag(model.notetypeID)
                }
                ForEach(model.notetypes) { notetype in
                    Text(notetype.name).tag(notetype.id)
                }
            } label: {
                Text("Note Type", bundle: .module)
            }
            .pickerStyle(.inline)
            if let startOcclusion {
                // An image occlusion note starts from its image.
                Section {
                    Button { startOcclusion(false) } label: {
                        Label { Text("Image Occlusion", bundle: .module) } icon: { Image(systemName: "rectangle.dashed") }
                    }
                    Button { startOcclusion(true) } label: {
                        Label { Text("Image Occlusion from Files", bundle: .module) } icon: { Image(systemName: "folder") }
                    }
                }
            }
        } label: {
            NoteChipLabel(
                title: Text("Note Type", bundle: .module), value: model.notetypeName ?? "", showsMenuIndicator: true
            )
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityIdentifier("note-type-chip")
    }

    private var deckMenu: some View {
        Menu {
            Picker(selection: deckSelection) {
                ForEach(model.decks) { deck in
                    Text(deck.name).tag(deck.id)
                }
            } label: {
                Text("Deck", bundle: .module)
            }
            .pickerStyle(.inline)
        } label: {
            NoteChipLabel(title: Text("Deck", bundle: .module), value: model.deckName ?? "", showsMenuIndicator: true)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityIdentifier("note-deck-chip")
    }
}

/// "Deck  Spanish ▾": what the chip chooses, then the choice. At the
/// accessibility text sizes the choice is below, with the chip's whole width
/// to wrap in.
private struct NoteChipLabel: View {
    let title: Text
    let value: String
    let showsMenuIndicator: Bool
    @Environment(\.hayakiTheme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 6) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    title.foregroundStyle(SemanticColor.secondaryInk)
                    Text(value).foregroundStyle(.primary)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                title.foregroundStyle(SemanticColor.secondaryInk)
                    .lineLimit(1)
                    .layoutPriority(1)
                Text(value)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if showsMenuIndicator {
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(SemanticColor.secondaryInk)
                    .accessibilityHidden(true)
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background { shape.fill(theme.surface) }
        .overlay { shape.strokeBorder(Color.secondary.opacity(0.35), lineWidth: 0.5) }
        // A 44-point target around the smaller capsule.
        .padding(.vertical, 4)
        .frame(minHeight: 44)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(Text(value))
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 18, style: .continuous) }
}

/// "Tags   jlpt::n3": a row that opens a screen, with what it holds now.
struct NoteDetailRow: View {
    let title: Text
    let systemImage: String
    let value: String

    var body: some View {
        LabeledContent {
            Text(value)
                .foregroundStyle(SemanticColor.secondaryInk)
                .lineLimit(2)
        } label: {
            Label { title } icon: {
                Image(systemName: systemImage).foregroundStyle(SemanticColor.secondaryInk)
            }
        }
    }
}

/// The note's tags, each removable, and a field to add more.
struct NoteTagsScreen: View {
    let model: NoteEditorModel
    /// What is typed but not added yet. The editor holds it, so that adding
    /// the note includes it.
    @Binding var newTag: String

    var body: some View {
        Form {
            Section {
                ForEach(model.tags, id: \.self) { tag in
                    HStack {
                        Label(tag, systemImage: "tag")
                        Spacer()
                        Button {
                            model.removeTag(tag)
                        } label: {
                            Label {
                                Text("Remove \(tag)", bundle: .module)
                            } icon: {
                                Image(systemName: "xmark.circle.fill")
                            }
                            .labelStyle(.iconOnly)
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .onDelete { offsets in
                    for tag in offsets.map({ model.tags[$0] }) { model.removeTag(tag) }
                }
                TextField(text: $newTag) {
                    Text("Add Tags", bundle: .module)
                }
                .noAutocapitalization()
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit(commit)
                .accessibilityIdentifier("new-tag")
            } footer: {
                Text("Separate tags with spaces.", bundle: .module)
            }
        }
        .formStyle(.grouped)
        .hayakiScrollBackground()
        .navigationTitle(Text("Tags", bundle: .module))
        .toolbarTitleDisplayModeInline()
        // Going back keeps a tag that was typed but not submitted.
        .onDisappear(perform: commit)
    }

    private func commit() {
        model.addTags(newTag)
        newTag = ""
    }
}

extension View {
    /// Inline titles and no automatic capitalisation exist only on iOS; the
    /// package also builds for macOS so its tests run there.
    @ViewBuilder
    func toolbarTitleDisplayModeInline() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    @ViewBuilder
    func noAutocapitalization() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.never)
        #else
        self
        #endif
    }
}
