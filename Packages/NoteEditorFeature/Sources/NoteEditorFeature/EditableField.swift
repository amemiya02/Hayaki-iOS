import Foundation

/// A field keeps its original HTML and changes only when the learner edits it.
public struct EditableField: Equatable, Sendable {
    public let name: String
    public let storedContent: String
    public private(set) var content: String { didSet { parsed = Parsed(content) } }
    /// Kept beside the content, since the screen reads every field again for
    /// each character typed in one of them.
    private var parsed: Parsed
    public var text: String { parsed.text }
    public var images: [String] { parsed.images }
    public var sounds: [String] { parsed.sounds }
    public var isEdited: Bool { !storedContent.utf8.elementsEqual(content.utf8) }

    /// Text that can be represented losslessly by the plain-text editor,
    /// with canonical image tags at its end.
    public var requiresMarkup: Bool { parsed.requiresMarkup }

    public init(name: String, storedContent: String) {
        self.name = name
        self.storedContent = storedContent
        content = storedContent
        parsed = Parsed(storedContent)
    }

    mutating func setText(_ text: String, replaceNewlines: Bool = true) {
        guard !requiresMarkup else { return }
        content = Self.plainHTML(text, keepingMediaOf: content, replaceNewlines: replaceNewlines)
    }

    mutating func setMarkup(_ markup: String) {
        content = markup
    }

    mutating func attachImage(named name: String) {
        content += Self.imageHTML(named: name)
    }

    mutating func removeImage(named name: String) {
        content = content.replacing(FieldMarkup.imageTag) { match in
            FieldMarkup.plainText(fromHTML: String(match.output.1)) == name
                ? ""
                : String(match.output.0)
        }
    }

    mutating func attachSound(named name: String) {
        content += "[sound:\(name)]"
    }

    mutating func removeSound(named name: String) {
        content = content.replacing(FieldMarkup.soundTag) { match in
            match.output.1 == name ? "" : String(match.output.0)
        }
    }

    mutating func replaceImage(named name: String, with replacement: String) {
        content = content.replacing(FieldMarkup.imageTag) { match in
            let source = match.output.1
            guard FieldMarkup.plainText(fromHTML: String(source)) == name else { return String(match.output.0) }
            return String(content[match.range.lowerBound..<source.startIndex])
                + FieldMarkup.escaped(replacement, quotes: true)
                + String(content[source.endIndex..<match.range.upperBound])
        }
    }

    private struct Parsed: Equatable {
        let text: String
        let images: [String]
        let sounds: [String]
        let requiresMarkup: Bool

        init(_ content: String) {
            let text = FieldMarkup.plainText(fromHTML: content.replacing(FieldMarkup.soundTag, with: ""))
            self.text = text
            images = FieldMarkup.imageNames(inHTML: content)
            sounds = content.matches(of: FieldMarkup.soundTag).map { String($0.output.1) }
            requiresMarkup = !content.utf8.elementsEqual(plainHTML(text, keepingMediaOf: content, replaceNewlines: true).utf8)
                && !content.utf8.elementsEqual(plainHTML(text, keepingMediaOf: content, replaceNewlines: false).utf8)
        }
    }

    private static func plainHTML(_ text: String, keepingMediaOf content: String, replaceNewlines: Bool) -> String {
        let attachments = content.matches(of: FieldMarkup.mediaTag).map { match in
            let value = String(match.output)
            if let image = FieldMarkup.imageNames(inHTML: value).first {
                return imageHTML(named: image)
            }
            return value
        }
        return FieldMarkup.html(fromPlainText: text, replaceNewlines: replaceNewlines) + attachments.joined()
    }

    private static func imageHTML(named name: String) -> String {
        "<img src=\"\(FieldMarkup.escaped(name, quotes: true))\">"
    }
}

/// Converting between field HTML and the plain text the editor shows.
enum FieldMarkup {
    /// Typed text as Anki stores it.
    static func html(fromPlainText text: String, replaceNewlines: Bool = true) -> String {
        let escapedText = escaped(text, quotes: false).replacingOccurrences(of: "\r\n", with: "\n")
        return replaceNewlines ? escapedText.replacingOccurrences(of: "\n", with: "<br>") : escapedText
    }

    static func escaped(_ text: String, quotes: Bool) -> String {
        var result = text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
        if quotes {
            result = result
                .replacingOccurrences(of: "\"", with: "&quot;")
                .replacingOccurrences(of: "'", with: "&#39;")
        }
        return result
    }

    /// The text of field HTML, without tags: line breaks and block ends
    /// become new lines and common character references are decoded.
    static func plainText(fromHTML html: String) -> String {
        guard !html.isEmpty else { return "" }
        var text = html.replacing(/<br\s*\/?>|<\/(div|p|li)>/.ignoresCase(), with: "\n")
        text = text.replacing(/<[^>]*>/, with: "")
        for (reference, character) in [
            ("&nbsp;", "\u{A0}"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&"),
        ] {
            text = text.replacingOccurrences(of: reference, with: character)
        }
        return text
    }

    nonisolated(unsafe) static let imageTag = /<img\b[^>]*?\ssrc\s*=\s*["']([^"']+)["'][^>]*>/.ignoresCase()

    nonisolated(unsafe) static let soundTag = /\[sound:([^\]]+)\]/
    nonisolated(unsafe) static let mediaTag = /<img\b[^>]*?\ssrc\s*=\s*["'][^"']+["'][^>]*>|\[sound:[^\]]+\]/.ignoresCase()

    /// The file names of the images a field's HTML shows.
    static func imageNames(inHTML html: String) -> [String] {
        html.matches(of: imageTag).map {
            plainText(fromHTML: String($0.output.1))
        }
    }
}
