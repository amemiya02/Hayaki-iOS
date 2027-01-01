import AnkiProto
import AppKit
import CollectionStore
import CollectionTesting
import Foundation
@testable import NoteEditorFeature
import SwiftUI
import Testing

/// Leaving the app with a note half written, and iOS ending it meanwhile: the
/// editor saves the draft and goes away, and a new one opens.
@MainActor
@Suite("Keeping a note while the app is away", .timeLimit(.minutes(1)))
struct SavedDraftTests {
    @Test("A note half written comes back with its deck, note type, fields and tags")
    func comesBack() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            let markup = "<div>tener</div>\n<b>que</b> &nbsp;“sí” が"
            try await leaveEditor(of: store, typedTags: "verbs b1") { editor in
                await editor.selectNotetype(named: "Basic (and reversed card)")
                editor.selectDeck(spanish)
                editor.setMarkup(markup, ofField: 0)
                editor.setText("to have\nto", ofField: 1)
                editor.addTags("Verbs")
            }

            let editor = NoteEditorModel(keepingDraftIn: store)
            await editor.load()

            #expect(editor.showsRestoredDraft)
            #expect(editor.hasChanges)
            #expect(editor.notetypeName == "Basic (and reversed card)")
            #expect(editor.deckName == "Spanish")
            #expect(Array(editor.fields[0].content.utf8) == Array(markup.utf8))
            #expect(editor.fields[1].text == "to have\nto")
            #expect(editor.tags == ["Verbs", "b1"])

            editor.setText("to have to", ofField: 1)
            #expect(!editor.showsRestoredDraft, "The learner went on with it")
            #expect(await editor.add().cardCount == 2)
        }
    }

    @Test("No file stays once the note is added, discarded or emptied", arguments: Ending.allCases)
    func removesTheFile(after ending: Ending) async throws {
        try await withTemporaryCollection { store in
            #expect(!store.keepsDraft)
            try await leaveEditor(of: store) { $0.setText("tener", ofField: 0) }
            #expect(store.keepsDraft)

            let editor = NoteEditorModel(keepingDraftIn: store)
            await editor.load()
            #expect(store.keepsDraft, "It is safe until the learner is done with it")
            switch ending {
            case .added: #expect(await editor.add().cardCount == 1)
            case .discarded: editor.abandonDraft()
            case .startedOver: try await editor.discardRestoredDraft()
            case .emptied:
                editor.setText("", ofField: 0)
                editor.saveDraft()
            }
            #expect(!store.keepsDraft)
            editor.saveDraft()
            #expect(!store.keepsDraft)

            let next = NoteEditorModel(keepingDraftIn: store)
            await next.load()
            #expect(!next.hasChanges)
        }
    }

    enum Ending: CaseIterable { case added, discarded, startedOver, emptied }

    @Test("No file stays once what the last note left in the editor is cleared as well", arguments: Leftover.allCases)
    func removesTheFile(afterClearing leftover: Leftover) async throws {
        try await withTemporaryCollection { store in
            try await leaveEditor(of: store) { editor in
                if leftover == .pinnedField { try await editor.setSticky(true, ofField: 1) }
                editor.setText("tener", ofField: 0)
                switch leftover {
                case .tag: editor.addTags("lesson1")
                case .pinnedField: editor.setText("Genki", ofField: 1)
                }
                #expect(await editor.add().cardCount == 1)
                editor.setText("hacer", ofField: 0)
                editor.saveDraft()
                #expect(store.keepsDraft)

                editor.setText("", ofField: 0)
                switch leftover {
                case .tag: editor.removeTag("lesson1")
                case .pinnedField: editor.setText("", ofField: 1)
                }
            }
            #expect(!store.keepsDraft)

            let next = NoteEditorModel(keepingDraftIn: store)
            await next.load()
            #expect(!next.showsRestoredDraft)
        }
    }

    enum Leftover: CaseIterable { case tag, pinnedField }

    @Test("A field, a tag or an image alone is enough to be kept", arguments: Content.allCases)
    func keeps(_ content: Content) async throws {
        try await withTemporaryCollection { store in
            let image = try TestImage.encoded(as: .png)
            try await leaveEditor(of: store, typedTags: content == .typedTag ? "verbs" : "") { editor in
                switch content {
                case .field: editor.setText("to have", ofField: 1)
                case .tag: editor.addTags("verbs")
                case .typedTag: break
                case .image: try await editor.startImageOcclusion(with: image)
                }
            }
            #expect(store.keepsDraft)

            let next = NoteEditorModel(keepingDraftIn: store)
            await next.load()
            #expect(next.showsRestoredDraft)
            #expect(next.hasChanges)
        }
    }

    enum Content: CaseIterable { case field, tag, typedTag, image }

    @Test("A note that came back with only a tag is no longer called restored once the tag is removed", arguments: [false, true])
    func removesTheOnlyTag(hasText: Bool) async throws {
        try await withTemporaryCollection { store in
            try await leaveEditor(of: store) { editor in
                editor.addTags("verbs")
                if hasText { editor.setText("tener", ofField: 0) }
            }
            let editor = NoteEditorModel(keepingDraftIn: store)
            await editor.load()
            #expect(editor.showsRestoredDraft)

            editor.removeTag("verbs")

            #expect(editor.hasChanges == hasText)
            #expect(editor.showsRestoredDraft == hasText)
        }
    }

    @Test("Starting over goes back to the note type and deck a new editor opens with")
    func startsOver() async throws {
        try await withTemporaryCollection { store in
            let spanish = try await store.addDeck(named: "Spanish")
            try await leaveEditor(of: store) { editor in
                try await editor.startImageOcclusion(with: TestImage.encoded(as: .png))
                editor.selectDeck(spanish)
                editor.addTags("anatomy")
            }
            let editor = NoteEditorModel(keepingDraftIn: store)
            await editor.load()
            #expect(editor.isImageOcclusion)

            try await editor.discardRestoredDraft()

            #expect(!editor.isImageOcclusion)
            #expect(editor.notetypeName == "Basic")
            #expect(editor.deckName == "Default")
            #expect(editor.tags.isEmpty)
            #expect(!editor.hasChanges)
            #expect(!editor.showsRestoredDraft)
        }
    }

    @Test("An image occlusion note comes back with its image, masks and text")
    func imageOcclusion() async throws {
        try await withTemporaryCollection { store in
            let image = try TestImage.encoded(as: .png)
            try await leaveEditor(of: store) { editor in
                try await editor.startImageOcclusion(with: image)
                editor.addOcclusionMask(in: CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4))
                editor.addOcclusionMask(in: CGRect(x: 0.5, y: 0.6, width: 0.2, height: 0.1), ellipse: true)
                editor.setOccludesInactiveMasks(true)
                editor.setText("The heart", ofField: 2)
            }

            let editor = NoteEditorModel(keepingDraftIn: store)
            await editor.load()

            #expect(editor.isImageOcclusion)
            #expect(editor.occlusionImageData != nil)
            #expect(editor.occlusionMasks.map(\.kind) == ["rect", "ellipse"])
            #expect(editor.occludesInactiveMasks)
            #expect(editor.fields.map(\.text).contains("The heart"))
            #expect(editor.showsRestoredDraft)
            #expect(await editor.add().cardCount == 2)
            #expect(!store.keepsDraft)
        }
    }

    @Test("If the note type has other fields now, or is gone, the first field holds all the text", arguments: [false, true])
    func noteTypeChanged(isGone: Bool) async throws {
        try await withTemporaryCollection { store in
            let choice = try #require(try await store.core.getNotetypeNames().entries.first { $0.name.hasPrefix("Basic (and") })
            try await leaveEditor(of: store) { editor in
                await editor.selectNotetype(named: choice.name)
                editor.setMarkup("<b>tener</b>", ofField: 0)
                editor.setText("to have", ofField: 1)
                editor.addTags("verbs")
            }
            let manager = NoteTypeManager(store: store)
            if isGone { try await store.modify(.removeNotetype(.with { $0.ntid = choice.id })) }
            let current = isGone ? try await store.core.getNotetypeIdByName(.with { $0.val = "Basic" }).ntid : choice.id
            #expect(try await manager.editFields(of: current, .rename(field: "Back", to: "Meaning")) == .saved)

            let editor = NoteEditorModel(keepingDraftIn: store)
            await editor.load()

            #expect(editor.notetypeName == (isGone ? "Basic" : choice.name))
            #expect(editor.fields[0].content == "<b>tener</b><br><br>to have")
            #expect(editor.fields[1].content.isEmpty)
            #expect(editor.tags == ["verbs"])
        }
    }

    @Test("Another profile and a shared note never meet the draft")
    func staysInItsOwnEditor() async throws {
        try await withTemporaryCollection { store in
            try await leaveEditor(of: store) { $0.setText("tener", ofField: 0) }

            try await withTemporaryCollection { otherProfile in
                let editor = NoteEditorModel(keepingDraftIn: otherProfile)
                await editor.load()
                #expect(!editor.hasChanges)
            }

            let shared = NoteEditorModel(store: store)
            await shared.load()
            #expect(!shared.hasChanges)
            shared.setText("hacer", ofField: 0)
            shared.saveDraft()
            #expect(await shared.add().cardCount == 1)

            let editor = NoteEditorModel(keepingDraftIn: store)
            await editor.load()
            #expect(editor.fields[0].text == "tener")
        }
    }

    @Test("A second window neither shows nor removes the note another one is still writing")
    func twoWindows() async throws {
        try await withTemporaryCollection { store in
            let first = NoteEditorModel(keepingDraftIn: store)
            await first.load()
            first.setText("tener", ofField: 0)
            first.saveDraft()

            let second = NoteEditorModel(keepingDraftIn: store)
            await second.load()
            #expect(!second.hasChanges)
            second.setText("hacer", ofField: 0)
            second.saveDraft()
            #expect(await second.add().cardCount == 1)
            #expect(store.keepsDraft)

            #expect(await first.add().cardCount == 1)
            #expect(!store.keepsDraft)
        }
    }

    @Test("The screen saves the note when the app leaves the foreground, and removes it once the learner empties the field")
    func leavingTheApp() async throws {
        try await withTemporaryCollection { store in
            let editor = NoteEditorModel(keepingDraftIn: store)
            let app = AppPhase()
            _ = NSApplication.shared
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 400, height: 800), styleMask: .borderless, backing: .buffered, defer: true
            )
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: ScreenInPhase(editor: editor, app: app))
            defer { window.contentView = nil }
            window.contentView?.layoutSubtreeIfNeeded()
            try await eventually("the editor open") { editor.state == .ready }
            editor.setText("tener", ofField: 0)
            #expect(!store.keepsDraft)

            app.phase = .background
            try await eventually("the draft saved") { store.keepsDraft }
            app.phase = .active
            editor.setText("", ofField: 0)
            try await eventually("the draft removed") { !store.keepsDraft }
        }
    }

    /// Writes in a new editor, then saves its draft and lets it go.
    private func leaveEditor(
        of store: CollectionStore, typedTags: String = "", writing: (NoteEditorModel) async throws -> Void
    ) async throws {
        let editor = NoteEditorModel(keepingDraftIn: store)
        await editor.load()
        try await writing(editor)
        editor.saveDraft(typedTags: typedTags)
    }
}

@MainActor
@Observable
private final class AppPhase {
    var phase = ScenePhase.active
}

private struct ScreenInPhase: View {
    let editor: NoteEditorModel
    let app: AppPhase

    var body: some View {
        NoteEditorScreen(sharedDraft: editor).environment(\.scenePhase, app.phase)
    }
}

private extension CollectionStore {
    var keepsDraft: Bool {
        FileManager.default.fileExists(atPath: location.folder.appendingPathComponent("AddNoteDraft.plist").path)
    }
}
