import AnkiProto
import Foundation
@testable import StudyFeature
import Testing

@Suite("StudyFeature invariants & counterexamples")
struct StudyInvariantsTests {
    @Test("Counterexample: CardSound rejects path traversal and normalizes NFD to NFC")
    func cardSoundPathTraversalBlocked() {
        let media = URL(filePath: "/tmp/hayaki-media", directoryHint: .isDirectory)
        let malicious = [
            "",
            ".",
            "..",
            "../secret.plist",
            "../../Library/Preferences/app.plist",
            "sub/dir.mp3",
            "sub\\dir.mp3",
            "evil\0.mp3",
        ]
        for name in malicious {
            let tag = Anki_CardRendering_AVTag.with { $0.soundOrVideo = name }
            #expect(CardSound(tag, mediaFolder: media) == nil, "Must reject unsafe sound name: \(name)")
        }

        // NFD decomposed Japanese/Latin filename normalizes to NFC inside mediaFolder.
        let nfd = "cafe\u{0301}.mp3"
        let tag = Anki_CardRendering_AVTag.with { $0.soundOrVideo = nfd }
        let sound = CardSound(tag, mediaFolder: media)
        guard case .file(let url) = sound else {
            Issue.record("Expected valid NFC file sound")
            return
        }
        #expect(url.lastPathComponent == "café.mp3")
        #expect(url.deletingLastPathComponent().standardizedFileURL == media.standardizedFileURL)
    }

    @Test("Property: PlayButtons.parse accepts valid q/a indices and rejects adversarial ids")
    func playButtonsParseProperty() {
        for idx in [0, 1, 7, 999] {
            #expect(PlayButtons.parse("q:\(idx)")?.isQuestion == true)
            #expect(PlayButtons.parse("q:\(idx)")?.index == idx)
            #expect(PlayButtons.parse("a:\(idx)")?.isQuestion == false)
            #expect(PlayButtons.parse("a:\(idx)")?.index == idx)
        }
        for bad in ["", "q:-1", "a:-5", "x:0", "q:abc", "q:0:1", ":0", "q:"] {
            #expect(PlayButtons.parse(bad) == nil)
        }
    }
}
