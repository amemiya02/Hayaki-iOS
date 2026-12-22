import HayakiAppearance
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import AVFoundation
import ImageIO
import UIKit
#endif

/// One field as a card: its name and its tools on one line, then its text,
/// then the images and sounds attached to it.
struct NoteFieldCard: View {
    let model: NoteEditorModel
    let index: Int
    let field: EditableField
    @FocusState.Binding var focusedField: Int?
    @Binding var selection: TextSelection?
    let showsMarkup: Bool
    let toggleMarkup: () -> Void
    let toggleSticky: () -> Void
    /// Picks the image of an image occlusion note; nil for other note types.
    let chooseOcclusionImage: (() -> Void)?
    @Environment(\.hayakiTheme) private var theme
    @State private var showsPhotos = false
    @State private var photo: PhotosPickerItem?
    @State private var isLoadingPhoto = false
    @State private var attachError: AttachImageError?
    @AppStorage(NoteEditorPreferences.replaceNewlinesKey) private var replaceNewlines = true
    #if os(iOS)
    @Environment(\.openURL) private var openURL
    @State private var media: EditorMediaRequest?
    @State private var importsFile = false
    @State private var importedTypes: [UTType] = [.image]
    @State private var clipboardHasNoImage = false
    @State private var camera = false
    @State private var cameraDenied = false
    @State private var cameraImage: Data?
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            // The header names the field, so the text field needs no prompt.
            TextField(text: text, selection: $selection, axis: .vertical) {
                Text(verbatim: "")
            }
            .lineLimit(3...12)
            .focused($focusedField, equals: index)
            .accessibilityLabel(Text(field.name))
            .accessibilityIdentifier("note-field-\(index)")
            .font(showsMarkup ? .body.monospaced() : .body)
            .disableMarkupAutocorrection(showsMarkup)
            .padding(.trailing, 12)
            ForEach(Array(Set(field.images)).sorted(), id: \.self) { name in
                ImageRow(file: model.localMediaFile(named: name), fieldName: field.name) {
                    #if os(iOS)
                    guard let file = model.localMediaFile(named: name) else { return }
                    Task {
                        do {
                            let data = try await NoteEditorModel.readMediaFile(file)
                            media = EditorMediaRequest(.image(data, replacing: name))
                        } catch {
                            attachError = .notStored(message: error.localizedDescription)
                        }
                    }
                    #endif
                } remove: {
                    model.removeImage(named: name, fromField: index)
                }
                .padding(.top, 8)
            }
            #if os(iOS)
            ForEach(Array(Set(field.sounds)).sorted(), id: \.self) { name in
                HStack {
                    Button {
                        if let file = model.localMediaFile(named: name) {
                            media = EditorMediaRequest(.playback(file))
                        }
                    } label: {
                        Label(name, systemImage: "play.circle")
                    }
                    .buttonStyle(.borderless)
                    Spacer()
                    Button(role: .destructive) {
                        model.removeSound(named: name, fromField: index)
                    } label: {
                        Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text("Remove Media", bundle: .module))
                }
            }
            #endif
        }
        .photosPicker(isPresented: $showsPhotos, selection: $photo, matching: .images, preferredItemEncoding: .current)
        #if os(iOS)
        .sheet(item: $media) { request in
            mediaSheet(request)
        }
        .fullScreenCover(isPresented: $camera, onDismiss: {
            if let data = cameraImage {
                cameraImage = nil
                media = EditorMediaRequest(.image(data, replacing: nil))
            }
        }) {
            EditorCamera { data in
                cameraImage = data
                camera = false
            }
            .ignoresSafeArea()
            // The editor behind a full-screen cover may count as gone.
            .keepingCollectionOpen(model.store)
        }
        .fileImporter(isPresented: $importsFile, allowedContentTypes: importedTypes) { result in
            Task {
                do {
                    let file = try result.get()
                    if UTType(filenameExtension: file.pathExtension)?.conforms(to: .image) == true {
                        let data = try await NoteEditorModel.readMediaFile(file)
                        media = EditorMediaRequest(.image(data, replacing: nil))
                    } else {
                        try await model.importMedia(from: file, toField: index)
                    }
                } catch {
                    attachError = .notStored(message: error.localizedDescription)
                }
            }
        }
        .alert(Text("Allow Camera Access", bundle: .module), isPresented: $cameraDenied) {
            Button(role: .cancel) {}
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: {
                Text("Open Settings", bundle: .module)
            }
        } message: {
            Text("Allow camera access in Settings to take a picture for this field.", bundle: .module)
        }
        .alert(Text("No Image on the Clipboard", bundle: .module), isPresented: $clipboardHasNoImage) {
            Button(role: .cancel) {} label: { Text("OK", bundle: .module) }
        } message: {
            Text("Copy an image, then paste it here.", bundle: .module)
        }
        #endif
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task { await attach(item) }
        }
        .alert(
            Text("Could Not Open Media", bundle: .module),
            isPresented: Binding(get: { attachError != nil }, set: { if !$0 { attachError = nil } }),
            presenting: attachError
        ) { _ in
            Button(role: .cancel) {} label: { Text("OK", bundle: .module) }
        } message: { error in
            switch error {
            case .notAnImage: Text("The selected item is not an image Hayaki can read.", bundle: .module)
            case .notStored(let message): Text(message)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text(field.name)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(SemanticColor.secondaryInk)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            if field.requiresMarkup {
                // Text this field holds cannot be shown without its HTML.
                Text("HTML", bundle: .module)
                    .font(.caption.monospaced())
                    .foregroundStyle(SemanticColor.secondaryInk)
                    .padding(.horizontal, 8)
            } else {
                Button(action: toggleMarkup) {
                    tool(showsMarkup ? "textformat" : "chevron.left.forwardslash.chevron.right")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(showsMarkup
                    ? Text("Edit \(field.name) as Text", bundle: .module)
                    : Text("Edit \(field.name) as HTML", bundle: .module))
                .accessibilityIdentifier("markup-field-\(index)")
            }
            if !model.isEditing {
                let pinned = model.isSticky(index)
                Button(action: toggleSticky) {
                    tool(pinned ? "pin.fill" : "pin", isOn: pinned)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("Pin \(field.name)", bundle: .module))
                .accessibilityHint(Text("A pinned field keeps its text for the next note", bundle: .module))
                .accessibilityAddTraits(pinned ? .isSelected : [])
                .accessibilityIdentifier("sticky-field-\(index)")
            }
            attachMenu
        }
    }

    /// The symbol of a tool in the header, with a 44-point target.
    private func tool(_ systemImage: String, isOn: Bool = false) -> some View {
        Image(systemName: systemImage)
            .font(.subheadline)
            .foregroundStyle(isOn ? theme.accent : SemanticColor.secondaryInk)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
    }

    private var attachMenu: some View {
        Menu {
            Section {
                Button { showsPhotos = true } label: {
                    Label { Text("Image", bundle: .module) } icon: { Image(systemName: "photo") }
                }
                #if os(iOS)
                Button { importFile(of: [.image]) } label: {
                    Label { Text("Image from Files", bundle: .module) } icon: { Image(systemName: "folder") }
                }
                Button { Task { await pasteImage() } } label: {
                    Label { Text("Paste Image", bundle: .module) } icon: { Image(systemName: "doc.on.clipboard") }
                }
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { Task { await openCamera() } } label: {
                        Label { Text("Camera", bundle: .module) } icon: { Image(systemName: "camera") }
                    }
                }
                Button { media = EditorMediaRequest(.drawing) } label: {
                    Label { Text("Drawing", bundle: .module) } icon: { Image(systemName: "pencil.tip") }
                }
                #endif
            }
            #if os(iOS)
            Section {
                Button { media = EditorMediaRequest(.recording) } label: {
                    Label { Text("Record Audio", bundle: .module) } icon: { Image(systemName: "mic") }
                }
                Button { importFile(of: [.audio]) } label: {
                    Label { Text("Audio File", bundle: .module) } icon: { Image(systemName: "waveform") }
                }
                Button { importFile(of: [.movie]) } label: {
                    Label { Text("Video File", bundle: .module) } icon: { Image(systemName: "film") }
                }
            }
            if let chooseOcclusionImage {
                Button(action: chooseOcclusionImage) {
                    Label { Text("Image Occlusion", bundle: .module) } icon: { Image(systemName: "rectangle.dashed") }
                }
            }
            #endif
        } label: {
            tool("paperclip")
        }
        .menuStyle(.button)
        .buttonStyle(.borderless)
        .disabled(isLoadingPhoto)
        .accessibilityLabel(Text("Attach to \(field.name)", bundle: .module))
        .accessibilityIdentifier("attach-field-\(index)")
    }

    #if os(iOS)
    private func importFile(of types: [UTType]) {
        importedTypes = types
        importsFile = true
    }

    private func openCamera() async {
        if await AVCaptureDevice.requestAccess(for: .video) { camera = true }
        else { cameraDenied = true }
    }

    private func pasteImage() async {
        let images = UIPasteboard.general.itemProviders.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.image.identifier)
        }
        guard let image = images.first else {
            clipboardHasNoImage = true
            return
        }
        do {
            try await model.pasteImage(await Self.imageData(from: image), intoField: index)
        } catch let error as AttachImageError {
            attachError = error
        } catch {
            attachError = .notStored(message: error.localizedDescription)
        }
    }

    private static func imageData(from provider: NSItemProvider) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadDataRepresentation(for: .image) { data, error in
                if let data { continuation.resume(returning: data) }
                else { continuation.resume(throwing: error ?? AttachImageError.notAnImage) }
            }
        }
    }

    @ViewBuilder
    private func mediaSheet(_ request: EditorMediaRequest) -> some View {
        switch request.kind {
        case .recording:
            EditorRecordingScreen { file in try await model.importMedia(from: file, toField: index) }
        case .drawing:
            EditorDrawingScreen { data in try await model.attachImage(data, toField: index) }
        case .playback(let file):
            EditorMediaPlayback(file: file)
        case .image(let data, let original):
            EditorMediaImage(data: data, existing: original != nil) { data, crop in
                if let original, let crop {
                    try await model.cropImage(named: original, to: crop, inField: index)
                } else if original == nil {
                    let edited: Data
                    if let crop { edited = try await ImageMedia.cropped(data, to: crop) }
                    else { edited = data }
                    try await model.attachImage(edited, toField: index)
                }
            }
        }
    }
    #endif

    private var text: Binding<String> {
        Binding(get: { showsMarkup ? field.content : field.text }, set: {
            if showsMarkup { model.setMarkup($0, ofField: index) }
            else { model.setText($0, ofField: index, replaceNewlines: replaceNewlines) }
        })
    }

    private func attach(_ item: PhotosPickerItem) async {
        isLoadingPhoto = true
        defer {
            isLoadingPhoto = false
            photo = nil
        }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                attachError = .notAnImage
                return
            }
            #if os(iOS)
            media = EditorMediaRequest(.image(data, replacing: nil))
            #else
            try await model.attachImage(data, toField: index)
            #endif
        } catch let error as AttachImageError {
            attachError = error
        } catch {
            attachError = .notStored(message: error.localizedDescription)
        }
    }
}

#if os(iOS)
private struct EditorMediaRequest: Identifiable {
    enum Kind {
        case image(Data, replacing: String?)
        case drawing
        case recording
        case playback(URL)
    }

    let id = UUID()
    let kind: Kind
    init(_ kind: Kind) { self.kind = kind }
}
#endif

/// An attached image, small, with a button to remove it from the field.
private struct ImageRow: View {
    let file: URL?
    let fieldName: String
    let open: () -> Void
    let remove: () -> Void
    #if canImport(UIKit)
    @State private var loadedImage: UIImage?
    #endif

    var body: some View {
        HStack {
            Button(action: open) {
                thumbnail
                    .frame(maxWidth: .infinity, maxHeight: 160, alignment: .leading)
            }
            .buttonStyle(.borderless)
            .disabled(file == nil)
            .accessibilityLabel(Text("Open Image in \(fieldName)", bundle: .module))
            Button(role: .destructive, action: remove) {
                Label {
                    Text("Remove Image", bundle: .module)
                } icon: {
                    Image(systemName: "minus.circle.fill")
                }
                .labelStyle(.iconOnly)
                .foregroundStyle(.red)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.borderless)
        }
        #if canImport(UIKit)
        .task(id: file) {
            guard let file else {
                loadedImage = nil
                return
            }
            let image = await Task.detached(priority: .userInitiated) {
                Self.decodeThumbnail(at: file, maxPixelSize: 480)
            }.value
            if !Task.isCancelled {
                loadedImage = image
            }
        }
        #endif
    }

    @ViewBuilder
    private var thumbnail: some View {
        #if canImport(UIKit)
        if let loadedImage {
            Image(uiImage: loadedImage)
                .resizable()
                .scaledToFit()
                .clipShape(.rect(cornerRadius: 6, style: .continuous))
        } else {
            Image(systemName: "photo")
                .foregroundStyle(.secondary)
        }
        #else
        Image(systemName: "photo")
        #endif
    }

    #if canImport(UIKit)
    private nonisolated static func decodeThumbnail(at url: URL, maxPixelSize: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
    #endif
}


private extension View {
    @ViewBuilder
    func disableMarkupAutocorrection(_ enabled: Bool) -> some View {
        #if os(iOS)
        if enabled { autocorrectionDisabled().textInputAutocapitalization(.never) }
        else { self }
        #else
        autocorrectionDisabled(enabled)
        #endif
    }
}
