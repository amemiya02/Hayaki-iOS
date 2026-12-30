@testable import NoteEditorFeature
import Testing

@Suite("FieldMarkup invariants & counterexamples")
struct FieldMarkupInvariantsTests {
    @Test("Counterexample: single quotes are escaped in HTML attributes and round-trip cleanly")
    func singleQuoteAttributeEscaping() {
        let evil = "it's a \"test\" & <tag>"
        let escaped = FieldMarkup.escaped(evil, quotes: true)
        #expect(!escaped.contains("'"))
        #expect(!escaped.contains("\""))
        #expect(escaped.contains("&#39;"))
        #expect(escaped.contains("&quot;"))
        #expect(FieldMarkup.plainText(fromHTML: escaped) == evil)
    }

    @Test("Property: EditableField image attach/remove round-trips with quotes in filename")
    func editableFieldImageRoundTrip() {
        let names = ["cat.png", "a'b.png", "x\"y.png", "photo & 1.jpg"]
        for name in names {
            var field = EditableField(name: "Front", storedContent: "hello")
            field.attachImage(named: name)
            #expect(field.images == [name])
            field.removeImage(named: name)
            #expect(field.images.isEmpty)
            #expect(field.text == "hello")
        }
    }

    /// The screen reads all fields again for each character typed in one.
    @Test("Reading ten long fields costs less than changing one of them")
    func readingDoesNotParse() {
        let html = String(repeating: "The quick brown fox &amp; the lazy dog.<br>", count: 48)
        var fields = (0..<10).map { EditableField(name: "Field \($0)", storedContent: html + "[sound:\($0).mp3]") }
        var changing = Duration.seconds(1), reading = Duration.seconds(1)
        for _ in 0..<5 {
            let typed = fields[0].text + "x"
            changing = min(changing, ContinuousClock().measure { fields[0].setText(typed) })
            reading = min(reading, ContinuousClock().measure {
                for field in fields {
                    #expect(!field.requiresMarkup && !field.text.isEmpty && field.images.isEmpty && field.sounds.count == 1)
                }
            })
        }
        #expect(fields[0].text.hasSuffix("xxxxx"))
        #expect(reading < changing)
    }
}
