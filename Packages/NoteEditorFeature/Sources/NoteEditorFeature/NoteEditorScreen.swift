import CollectionStore
import HayakiAppearance
import PhotosUI
import SwiftUI

public enum NoteEditorPreferences {
    public static let replaceNewlinesKey = "hayaki.editor.replaceNewlines"
}

/// Adds or edits notes in a sheet. When adding, the editor stays open for
/// the next note.
public struct NoteEditorScreen: View {
    @State private var model: NoteEditorModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var isBusy = false
    @State private var confirmDeletion = false
    @State private var confirmDiscard = false
    @State private var confirmDiscardForConversion = false
    @State private var showingConversion = false
    @State private var preview: PreviewRequest?
    @State private var newTag = ""
    #if os(iOS)
    @State private var occlusionPhoto: PhotosPickerItem?
    @State private var showsOcclusionPhotos = false
    @State private var showsOcclusionFiles = false
    @State private var pendingOcclusionImage: Data?
    #endif
    @State private var markupFields: Set<Int> = []
    @State private var selections: [Int: TextSelection] = [:]
    @AppStorage("noteEditorToolbarLayout") private var toolbarLayout = EditorToolbarLayout.scroll
    private let onDelete: () -> Void
    private let finishesAfterAdding: Bool
    @State private var warning: AddWarning?
    @State private var refusal: AddProblem?
    @State private var failure: String?
    @State private var added: AddedNote?
    @FocusState private var focusedField: Int?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.hayakiTheme) private var theme

    public init(store: CollectionStore, homeDeckID: Int64? = nil) {
        _model = State(initialValue: NoteEditorModel(keepingDraftIn: store, homeDeckID: homeDeckID))
        onDelete = {}
        finishesAfterAdding = false
    }

    public init(sharedDraft model: NoteEditorModel) {
        _model = State(initialValue: model)
        onDelete = {}
        finishesAfterAdding = true
    }

    public init(store: CollectionStore, editingCardID: Int64, onDelete: @escaping () -> Void = {}) {
        _model = State(initialValue: NoteEditorModel(store: store, editingCardID: editingCardID))
        self.onDelete = onDelete
        finishesAfterAdding = false
    }

    public var body: some View {
        NavigationStack {
            editorContent
                .navigationTitle(model.isEditing ? Text("Edit Note", bundle: .module) : Text("Add Note", bundle: .module))
                .toolbarTitleDisplayModeInline()
                .toolbar {
                    if !model.isEditing {
                        // The bar reads "Add"; VoiceOver keeps the screen's
                        // full name, apart from the Add button beside it.
                        ToolbarItem(placement: .principal) {
                            Text("Add", bundle: .module)
                                .font(.headline)
                                .accessibilityLabel(Text("Add Note", bundle: .module))
                                .accessibilityAddTraits(.isHeader)
                        }
                    }
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close, action: close)
                            .disabled(isBusy)
                    }
                    ToolbarItemGroup(placement: .primaryAction) {
                        if model.isEditing {
                            Button {
                                Task { await showPreview() }
                            } label: {
                                Label { Text("Preview", bundle: .module) } icon: { Image(systemName: "eye") }
                            }
                            .accessibilityIdentifier("preview-note")
                            .disabled(model.state != .ready || isBusy)
                        }
                        editorMenu
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(role: .confirm) {
                            Task { await submit() }
                        } label: {
                            // While disabled the button has no accent behind
                            // its label, so the system dims the label.
                            if canSubmit { submitLabel.hayakiProminentLabel() }
                            else { submitLabel }
                        }
                        .accessibilityIdentifier("submit-note")
                        .disabled(!canSubmit)
                        .keyboardShortcut(.return, modifiers: .command)
                    }
                }
                .navigationDestination(isPresented: isPresent($preview)) {
                    if let preview {
                        NotePreviewScreen(
                            cards: preview.cards,
                            initialOrdinal: model.preferredPreviewOrdinal,
                            mediaFolder: model.mediaFolder,
                            inlineImage: preview.inlineImage
                        )
                    }
                }
        }
        .task {
            await model.load()
            if model.showsRestoredDraft {
                AccessibilityNotification.Announcement(String(localized: "Draft restored", bundle: .module)).post()
            }
        }
        // iOS may end the app while the learner is elsewhere.
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.saveDraft(typedTags: newTag) }
        }
        .onChange(of: hasUnsavedText) { _, unsaved in
            if !unsaved { model.saveDraft() }
        }
        .keepingCollectionOpen(model.store)
        #if os(iOS)
        .onChange(of: occlusionPhoto) { _, item in
            guard let item else { return }
            Task {
                defer { occlusionPhoto = nil }
                do {
                    if let data = try await item.loadTransferable(type: Data.self) {
                        await chooseOcclusionImage(data)
                    }
                } catch {
                    failure = error.localizedDescription
                }
            }
        }
        .photosPicker(
            isPresented: $showsOcclusionPhotos, selection: $occlusionPhoto,
            matching: .images, preferredItemEncoding: .current
        )
        .fileImporter(isPresented: $showsOcclusionFiles, allowedContentTypes: [.image]) { result in
            Task {
                do {
                    await chooseOcclusionImage(try await NoteEditorModel.readMediaFile(result.get()))
                } catch {
                    failure = error.localizedDescription
                }
            }
        }
        .alert(Text("Replace This Draft?", bundle: .module), isPresented: isPresent($pendingOcclusionImage), presenting: pendingOcclusionImage) { data in
            Button(role: .destructive) {
                Task { await startOcclusion(data) }
            } label: {
                Text("Replace Draft", bundle: .module)
            }
            Button(role: .cancel) {}
        } message: { _ in
            Text("The image occlusion note uses different fields.", bundle: .module)
        }
        #endif
        .interactiveDismissDisabled(isBusy || hasUnsavedText)
        .alert(Text("Discard Changes?", bundle: .module), isPresented: $confirmDiscard) {
            Button(role: .destructive) {
                model.abandonDraft()
                dismiss()
            } label: {
                Text("Discard", bundle: .module)
            }
            Button(role: .cancel) {}
        }
        .sheet(isPresented: $showingConversion) {
            if let conversion = model.noteTypeConversion() {
                ChangeNoteTypeScreen(model: conversion, onSave: reloadAfterConversion)
            }
        }
        .alert(Text("Discard Changes?", bundle: .module), isPresented: $confirmDiscardForConversion) {
            Button(role: .destructive) {
                model.discardDraft()
                resetFieldInput()
                showingConversion = true
            } label: {
                Text("Discard", bundle: .module)
            }
            Button(role: .cancel) {}
        } message: {
            Text("Changing the note type uses the saved note.", bundle: .module)
        }
        .alert(Text("Delete Note?", bundle: .module), isPresented: $confirmDeletion) {
            Button(role: .destructive) {
                Task { await deleteNote() }
            } label: {
                Text("Delete", bundle: .module)
            }
            Button(role: .cancel) {} label: { Text("Cancel", bundle: .module) }
        } message: {
            Text("This deletes the note and all its cards.", bundle: .module)
        }
        .alert(warningTitle, isPresented: isPresent($warning), presenting: warning) { warning in
            Button {
                Task { await submit(confirming: warning) }
            } label: {
                if model.isEditing { Text("Save Anyway", bundle: .module) }
                else { Text("Add Anyway", bundle: .module) }
            }
            Button(role: .cancel) {}
        } message: { warning in
            warningMessage(warning)
        }
        .alert(refusalTitle, isPresented: isPresent($refusal), presenting: refusal) { _ in
            Button(role: .cancel) {} label: { Text("OK", bundle: .module) }
        } message: { refusal in
            refusalMessage(refusal)
        }
        .alert(Text("Could Not Change the Note", bundle: .module), isPresented: isPresent($failure), presenting: failure) { _ in
            Button(role: .cancel) {} label: { Text("OK", bundle: .module) }
        } message: { message in
            Text(message)
        }
    }

    private var editorContent: some View {
        GeometryReader { geometry in
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 0) {
                        banner
                        if model.state == .ready {
                            EditorFormattingToolbar(
                                layout: toolbarLayout, isCloze: model.isCloze, isEditingField: focusedField != nil,
                                availableHeight: geometry.size.height, format: applyFormat
                            )
                            .disabled(isBusy)
                        }
                    }
                    .animation(.default, value: model.showsRestoredDraft)
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView()
        case .failed(let message):
            ContentUnavailableView {
                Label {
                    if model.isEditing { Text("Could Not Open the Note", bundle: .module) }
                    else { Text("Could Not Start a Note", bundle: .module) }
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
            } description: {
                Text(message)
            }
        case .ready:
            form.disabled(isBusy)
        }
    }

    private var form: some View {
        Form {
            Section {
                NoteDestinationChips(
                    model: model, notetypeSelection: notetypeSelection, deckSelection: deckSelection,
                    changeNoteType: changeNoteType, startOcclusion: startOcclusionAction
                )
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            #if os(iOS)
            if model.isImageOcclusion { occlusionSections }
            #endif
            ForEach(Array(model.fields.enumerated()).filter { model.showsEditor(forField: $0.offset) }, id: \.offset) { index, field in
                Section { fieldCard(index, field) }
            }
            detailSection
        }
        .formStyle(.grouped)
        .listSectionSpacingCompact()
        // The chips belong to the bar above them.
        .contentMargins(.top, 4, for: .scrollContent)
        .hayakiScrollBackground()
    }

    private func fieldCard(_ index: Int, _ field: EditableField) -> some View {
        let canChooseImage = model.isImageOcclusion && !model.isEditing
        return NoteFieldCard(
            model: model, index: index, field: field,
            focusedField: $focusedField,
            selection: Binding(get: { selections[index] }, set: { selections[index] = $0 }),
            showsMarkup: field.requiresMarkup || markupFields.contains(index),
            toggleMarkup: {
                selections[index] = nil
                if markupFields.contains(index) { markupFields.remove(index) }
                else { markupFields.insert(index) }
            },
            toggleSticky: { Task { await setSticky(index) } },
            chooseOcclusionImage: canChooseImage ? { chooseOcclusionPhoto() } : nil
        )
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 12, trailing: 4))
    }

    /// What else the note has: its tags, and the cards it makes.
    private var detailSection: some View {
        Section {
            NavigationLink {
                NoteTagsScreen(model: model, newTag: $newTag)
            } label: {
                NoteDetailRow(
                    title: Text("Tags", bundle: .module), systemImage: "tag",
                    value: model.tags.joined(separator: ", ")
                )
            }
            .accessibilityIdentifier("note-tags")
            Button {
                Task { await showPreview() }
            } label: {
                HStack {
                    NoteDetailRow(
                        title: Text("Cards", bundle: .module), systemImage: "rectangle.on.rectangle",
                        value: model.cardNames.joined(separator: ", ")
                    )
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("Shows a preview of each card", bundle: .module))
            .accessibilityIdentifier("note-cards")
        }
    }

    #if os(iOS)
    /// The image and its masks, or the way to choose the image.
    @ViewBuilder
    private var occlusionSections: some View {
        if let data = model.occlusionImageData {
            ImageOcclusionEditor(model: model, data: data)
        } else if model.isEditing {
            Section {
                Text("The image file is missing from this collection.", bundle: .module)
            } header: {
                Text("Image Occlusion", bundle: .module)
            }
        } else {
            // Without its image this note makes no cards.
            Section {
                Button { showsOcclusionPhotos = true } label: {
                    Label { Text("Choose Image", bundle: .module) } icon: { Image(systemName: "rectangle.dashed") }
                }
                .accessibilityIdentifier("start-image-occlusion")
                Button { showsOcclusionFiles = true } label: {
                    Label { Text("Choose Image from Files", bundle: .module) } icon: { Image(systemName: "folder") }
                }
            }
            .fontWeight(.semibold)
        }
    }
    #endif

    private var submitLabel: some View {
        Group {
            if model.isEditing { Text("Save", bundle: .module) }
            else { Text("Add", bundle: .module) }
        }
        .fontWeight(.semibold)
    }

    private var canSubmit: Bool {
        model.state == .ready && !isBusy && (model.isEditing || model.firstFieldHasContent)
    }

    /// Starts an image occlusion note from a photo or a file, offered with
    /// the note types since it is one; nil where that is not possible.
    private var startOcclusionAction: ((_ fromFiles: Bool) -> Void)? {
        #if os(iOS)
        guard !model.isEditing else { return nil }
        return { fromFiles in
            if fromFiles { showsOcclusionFiles = true }
            else { showsOcclusionPhotos = true }
        }
        #else
        return nil
        #endif
    }

    private func chooseOcclusionPhoto() {
        #if os(iOS)
        showsOcclusionPhotos = true
        #endif
    }

    private var editorMenu: some View {
        Menu {
            Picker(selection: $toolbarLayout) {
                ForEach(EditorToolbarLayout.allCases, id: \.self) { layout in
                    layout.title.tag(layout)
                }
            } label: {
                Text("Toolbar Layout", bundle: .module)
            }
            if model.isEditing {
                Button(role: .destructive) {
                    confirmDeletion = true
                } label: {
                    Label { Text("Delete Note", bundle: .module) } icon: { Image(systemName: "trash") }
                }
            }
        } label: {
            Label { Text("Editor Options", bundle: .module) } icon: { Image(systemName: "ellipsis") }
        }
        .disabled(model.state != .ready || isBusy)
    }

    #if os(iOS)
    private func chooseOcclusionImage(_ data: Data) async {
        if !model.isImageOcclusion && model.hasChanges {
            pendingOcclusionImage = data
        } else {
            await startOcclusion(data)
        }
    }

    private func startOcclusion(_ data: Data) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        commitTags()
        do {
            try await model.startImageOcclusion(with: data)
            resetFieldInput()
        } catch {
            failure = error.localizedDescription
        }
    }
    #endif

    private var hasUnsavedText: Bool {
        model.hasChanges || !newTag.isEmpty || model.keptText != nil
    }

    private func close() {
        if hasUnsavedText { confirmDiscard = true }
        else { dismiss() }
    }

    private func changeNoteType() {
        if model.hasChanges || !newTag.isEmpty { confirmDiscardForConversion = true }
        else { showingConversion = true }
    }

    private func reloadAfterConversion() async {
        do {
            try await model.reloadAfterNoteTypeChange()
            resetFieldInput()
        } catch {
            failure = error.message
        }
    }

    private func resetFieldInput() {
        selections = [:]
        markupFields = []
        focusedField = nil
        newTag = ""
    }

    private func commitTags() {
        model.addTags(newTag)
        newTag = ""
    }

    private func submit(confirming accepted: AddWarning? = nil) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        commitTags()
        if model.isEditing {
            switch await model.save(confirming: accepted) {
            case .saved: dismiss()
            case .needsConfirmation(let warning): self.warning = warning
            case .refused(let problem): refusal = problem
            case .failed(let message): failure = message
            }
        } else {
            switch await model.add(confirming: accepted) {
            case .added(let note):
                if finishesAfterAdding {
                    dismiss()
                    return
                }
                withAnimation { added = note }
                markupFields = []
                selections = [:]
                focusedField = model.isImageOcclusion ? nil : 0
                AccessibilityNotification.Announcement(addedMessage(note)).post()
            case .needsConfirmation(let warning): self.warning = warning
            case .refused(let problem): refusal = problem
            case .failed(let message): failure = message
            }
        }
    }

    private func deleteNote() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await model.delete()
            onDelete()
            dismiss()
        } catch {
            failure = error.message
        }
    }

    private func showPreview() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        commitTags()
        do {
            preview = PreviewRequest(cards: try await model.preview(), inlineImage: model.previewImage())
        } catch {
            failure = error.message
        }
    }

    private func setSticky(_ index: Int) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await model.setSticky(!model.isSticky(index), ofField: index)
        } catch {
            failure = error.message
        }
    }

    private func applyFormat(_ format: EditorTextFormat) {
        guard let index = focusedField, model.fields.indices.contains(index) else { return }
        let field = model.fields[index]
        let editingMarkup = field.requiresMarkup || markupFields.contains(index)
        let selection: Range<String.Index>?
        if case .selection(let range) = selections[index]?.indices {
            selection = range
        } else {
            selection = nil
        }
        let result = format.apply(to: field, selection: selection, editingMarkup: editingMarkup, fields: model.fields)
        model.setMarkup(result.html, ofField: index)
        markupFields.insert(index)
        selections[index] = TextSelection(range: result.selection)
        focusedField = index
    }

    /// "Added to Spanish · Undo", for four seconds. VoiceOver needs longer
    /// to reach it, so with VoiceOver it stays until the next note is added.
    /// "Note removed · Restore" stays until the learner answers it, since it
    /// holds the only copy of what they wrote. "Draft restored · Discard"
    /// stays until they go on writing.
    @ViewBuilder
    private var banner: some View {
        if let added {
            bannerRow(systemImage: "checkmark", message: Text(addedMessage(added))) {
                if added.canUndo {
                    bannerButton(Text("Undo", bundle: .module)) { await undoAdding(added) }
                        .accessibilityIdentifier("undo-added-note")
                }
            }
            .accessibilityIdentifier("added-banner")
            .task(id: added.noteID) {
                guard !voiceOverEnabled else { return }
                try? await Task.sleep(for: .seconds(4))
                if !Task.isCancelled { withAnimation { self.added = nil } }
            }
        } else if let kept = model.keptText {
            bannerRow(systemImage: "arrow.uturn.backward", message: keptMessage(kept)) {
                HStack(spacing: 0) {
                    bannerButton(Text("Restore", bundle: .module)) { await restoreKeptText() }
                        .accessibilityIdentifier("restore-kept-text")
                    Button {
                        withAnimation { model.discardKeptText() }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(SemanticColor.secondaryInk)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy)
                    .accessibilityLabel(Text("Discard", bundle: .module))
                }
            }
            .accessibilityIdentifier("kept-text-banner")
        } else if model.showsRestoredDraft {
            bannerRow(systemImage: "clock.arrow.circlepath", message: Text("Draft restored", bundle: .module)) {
                bannerButton(Text("Discard", bundle: .module)) { await discardRestoredDraft() }
                    .accessibilityIdentifier("discard-restored-draft")
            }
            .accessibilityIdentifier("restored-draft-banner")
        }
    }

    private func bannerRow(
        systemImage: String, message: Text, @ViewBuilder actions: () -> some View
    ) -> some View {
        // At the accessibility text sizes the buttons go below the message.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                message
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            actions()
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .frame(minHeight: 52)
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .accessibilityElement(children: .contain)
        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
    }

    private func bannerButton(_ title: Text, action: @escaping () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            title
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.accent)
                .padding(.horizontal, 14)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
    }

    private func keptMessage(_ kept: KeptText) -> Text {
        switch kept {
        case .removedNote: Text("Note removed", bundle: .module)
        case .replacedDraft: Text("Draft replaced", bundle: .module)
        }
    }

    private func addedMessage(_ note: AddedNote) -> String {
        String(localized: "Added to \(note.deckName)", bundle: .module)
    }

    private func undoAdding(_ note: AddedNote) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        withAnimation { added = nil }
        do {
            try await model.undoAdding(note)
            selections = [:]
            AccessibilityNotification.Announcement(String(localized: "Note removed", bundle: .module)).post()
        } catch {
            failure = error.message
        }
    }

    private func restoreKeptText() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        commitTags()
        do {
            try await model.restoreKeptText()
            resetFieldInput()
        } catch {
            failure = error.message
        }
    }

    private func discardRestoredDraft() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await model.discardRestoredDraft()
            resetFieldInput()
        } catch {
            failure = error.message
        }
    }

    // MARK: Messages

    private var warningTitle: Text {
        switch warning {
        case .duplicate: Text("Duplicate Note", bundle: .module)
        case .noClozeDeletions, nil: Text("No Cloze Deletions", bundle: .module)
        }
    }

    private func warningMessage(_ warning: AddWarning) -> Text {
        switch warning {
        case .duplicate:
            Text("Another note of this note type has the same first field.", bundle: .module)
        case .noClozeDeletions:
            Text("This is a cloze note type, but the note has no cloze deletions, such as {{c1::text}}.", bundle: .module)
        }
    }

    private var refusalTitle: Text {
        model.isEditing ? Text("Cannot Save the Note", bundle: .module) : Text("Cannot Add the Note", bundle: .module)
    }

    private func refusalMessage(_ problem: AddProblem) -> Text {
        switch problem {
        case .firstFieldEmpty:
            Text("The first field is empty.", bundle: .module)
        case .clozeOutsideClozeNotetype:
            Text("Cloze deletions can only be used with a cloze note type.", bundle: .module)
        case .clozeOutsideClozeField:
            Text("Cloze deletions can only be used in the note type's cloze field, usually the first.", bundle: .module)
        }
    }

    // MARK: Bindings

    private func selectNotetype(_ id: Int64) async {
        guard !isBusy, id != model.notetypeID else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await model.selectNotetype(id)
            selections = [:]
            markupFields = []
        } catch {
            failure = error.message
        }
    }

    private var notetypeSelection: Binding<Int64> {
        Binding(get: { model.notetypeID }, set: { id in
            Task { await selectNotetype(id) }
        })
    }

    private var deckSelection: Binding<Int64> {
        Binding(get: { model.deckID }, set: { model.selectDeck($0) })
    }

    private func isPresent<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }
}

private struct PreviewRequest {
    let cards: [DraftCard]
    let inlineImage: (name: String, dataURL: String)?
}

private extension View {
    /// The field cards sit close together, as one group. The spacing exists
    /// only on iOS.
    @ViewBuilder
    func listSectionSpacingCompact() -> some View {
        #if os(iOS)
        listSectionSpacing(12)
        #else
        self
        #endif
    }
}
