import BrowseFeature
import Foundation
import ObjectiveC
import Synchronization
import Testing

@Suite("Row formatting")
struct RowFormattingTests {
    @Test("A thousand rows share one date formatter for the text shown and one for the text spoken")
    func sharedFormatters() throws {
        // Canadian French, which no other test formats a due date in.
        let locale = Locale(identifier: "fr_CA")
        let created = try FormatterCount(locale: locale)
        for days in 1...1000 {
            let label = DueLabel(kind: .review, timing: .inDays(days))
            #expect(!label.text(locale: locale).isEmpty)
            #expect(!label.spokenText(locale: locale).isEmpty)
        }
        #expect(created.count > 0)
        #expect(created.count <= 2)
    }
}

/// Counts the relative date formatters set up for one locale from now on, by
/// listening to the setter each new one goes through.
private final class FormatterCount: Sendable {
    private let total = Mutex(0)
    var count: Int { total.withLock { $0 } }

    init(locale: Locale) throws {
        let selector = #selector(setter: RelativeDateTimeFormatter.locale)
        let setter = try #require(class_getInstanceMethod(RelativeDateTimeFormatter.self, selector))
        typealias Setter = @convention(c) (AnyObject, Selector, NSLocale?) -> Void
        let original = unsafeBitCast(method_getImplementation(setter), to: Setter.self)
        let identifier = locale.identifier
        let counting: @convention(block) (AnyObject, NSLocale?) -> Void = { formatter, new in
            if new?.localeIdentifier == identifier { self.total.withLock { $0 += 1 } }
            original(formatter, selector, new)
        }
        method_setImplementation(setter, imp_implementationWithBlock(counting))
    }
}
