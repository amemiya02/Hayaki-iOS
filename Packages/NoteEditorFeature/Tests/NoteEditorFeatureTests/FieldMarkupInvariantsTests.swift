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
}
