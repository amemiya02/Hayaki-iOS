@testable import DecksFeature
import Foundation
import SwiftUI
import Testing

@MainActor
@Suite("What the Today strip and the Study action show")
struct TodayStripTests {
    private func summary(
        new: Int = 0, learning: Int = 0, due: Int = 0, studied: Int = 0, minutes: Int? = nil, next: TodaySummary.Next? = nil
    ) -> TodaySummary {
        TodaySummary(counts: DeckCounts(new: new, learning: learning, due: due), studied: studied, minutes: minutes, next: next)
    }

    private func strings(_ language: String) throws -> (bundle: Bundle, locale: Locale) {
        let url = try #require(Bundle.module.url(forResource: language, withExtension: "lproj"))
        return (try #require(Bundle(url: url)), Locale(identifier: language))
    }

    @Test("The bar ends at the margin however small a part is, and each part can be seen", arguments: [
        [1, 1320], [1320, 120, 38, 2150], [240, 12], [1, 1, 1, 10_000], [9000, 1, 2, 3], [5], [2, 1], [7, 7, 7, 7],
    ])
    func barFillsItsWidth(counts: [Int]) throws {
        for width: CGFloat in [353, 280.5, 40] {
            let widths = TodayBar.widths(of: counts, in: width)
            let gaps = TodayBar.gap * CGFloat(counts.count - 1)
            #expect(abs(widths.reduce(gaps, +) - width) < 0.001, "\(widths) in \(width)")
            #expect(widths.allSatisfy { $0 >= 6 }, "\(widths) in \(width)")
            for (count, segment) in zip(counts, widths) {
                for (other, otherSegment) in zip(counts, widths) where count < other {
                    #expect(segment <= otherSegment, "\(widths) in \(width)")
                }
            }
        }
    }

    @Test("Parts that are long enough share the bar in proportion")
    func barIsInProportion() {
        #expect(TodayBar.widths(of: [100, 300], in: 402) == [100, 300])
        // Before the first layout there is no width to share.
        #expect(TodayBar.widths(of: [1, 2, 3], in: 0) == [0, 0, 0])
    }

    @Test("When the words take two lines, the last count does not stand alone if the first line can spare one")
    func wrapping() {
        func lines(_ widths: [CGFloat], in width: CGFloat) -> [[Int]] { WrappingRow.lines(of: widths, spacing: 12, in: width) }

        #expect(lines([80, 60, 60, 70], in: 306) == [[0, 1, 2, 3]])
        #expect(lines([80, 60, 60, 70], in: 305) == [[0, 1], [2, 3]])
        // Three: the first line keeps its two.
        #expect(lines([80, 60, 60], in: 200) == [[0, 1], [2]])
        // No room for two on the last line.
        #expect(lines([10, 10, 80, 100], in: 150) == [[0, 1, 2], [3]])
        #expect(lines([200, 200], in: 150) == [[0], [1]])
        #expect(lines([], in: 150) == [])
    }

    @Test("The words follow the bar: studied once something was, then every queue, also an empty one")
    func legendOrder() {
        func kinds(_ summary: TodaySummary) -> [TodayPart.Kind] { TodayPart.legend(of: summary).map(\.kind) }

        #expect(kinds(summary(due: 12, studied: 240)) == [.studied, .new, .learning, .due])
        #expect(kinds(summary(new: 2, learning: 1)) == [.new, .learning, .due])
        #expect(kinds(summary(studied: 124, next: .learning(inSeconds: 480))) == [.studied])
    }

    @Test("In the words, the number stands out while there are cards", arguments: [
        ("en", "1,320 studied", "1,320"), ("zh-Hans", "已学 1,320 张", "1,320"), ("ja", "1,320 枚学習済み", "1,320"),
    ])
    func legendNumber(language: String, words: String, number: String) throws {
        let (bundle, locale) = try strings(language)
        func emphasized(_ part: TodayPart) -> [String] {
            let text = TodayCopy.legend(part, bundle: bundle, locale: locale)
            return text.runs
                .filter { $0[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] == .primary }
                .map { String(text[$0.range].characters) }
        }
        let studied = TodayPart(kind: .studied, count: 1320)
        #expect(String(TodayCopy.legend(studied, bundle: bundle, locale: locale).characters) == words)
        #expect(emphasized(studied) == [number])
        #expect(emphasized(TodayPart(kind: .new, count: 0)) == [])
    }

    @Test("From an hour on, the time left is in hours and minutes", arguments: [
        ("en", ["about 59 min", "about 1 hr", "about 2 hr 37 min"]),
        ("zh-Hans", ["约 59 分钟", "约 1小时", "约 2小时37分钟"]),
        ("ja", ["約 59 分", "約 1時間", "約 2時間37分"]),
    ])
    func timeLeft(language: String, expected: [String]) throws {
        let (bundle, locale) = try strings(language)
        for (minutes, text) in zip([59, 60, 157], expected) {
            let headline = TodayCopy.headline(summary(due: 800, minutes: minutes), bundle: bundle, locale: locale)
            #expect(String(headline.characters).hasSuffix(" · " + text), "\(headline.characters)")
        }
    }

    @Test("The strip counts down to the next card in the same words", arguments: [
        ("en", "Next card in 8 min", "Next card in 1 hr 5 min"),
        ("zh-Hans", "下一张卡片 8 分钟后到期", "下一张卡片 1小时5分钟后到期"),
        ("ja", "次のカードは 8 分後", "次のカードは 1時間5分後"),
    ])
    func nextCard(language: String, minutes: String, hours: String) throws {
        let (bundle, locale) = try strings(language)
        #expect(TodayCopy.next(.learning(inSeconds: 480), bundle: bundle, locale: locale) == minutes)
        #expect(TodayCopy.next(.learning(inSeconds: 3841), bundle: bundle, locale: locale) == hours)
    }

    @Test("The Study action shows the collection's cards and time", arguments: [
        ("en", "29 cards · 10 min", "1 card · 1 min", "800 cards · 2 hr 37 min", "29 cards"),
        ("zh-Hans", "29 张 · 10 分钟", "1 张 · 1 分钟", "800 张 · 2小时37分钟", "29 张"),
        ("ja", "29 枚 · 10 分", "1 枚 · 1 分", "800 枚 · 2時間37分", "29 枚"),
    ])
    func studyDetail(language: String, short: String, one: String, long: String, withoutTime: String) throws {
        let (bundle, locale) = try strings(language)
        func detail(_ summary: TodaySummary) -> String { TodayCopy.studyDetail(summary, bundle: bundle, locale: locale) }

        #expect(detail(summary(new: 15, due: 14, minutes: 10)) == short)
        #expect(detail(summary(new: 1, minutes: 1)) == one)
        #expect(detail(summary(due: 800, minutes: 157)) == long)
        #expect(detail(summary(new: 15, due: 14)) == withoutTime)
    }

    @Test("VoiceOver reads the Study action with the deck it starts with", arguments: [
        ("en", "Study, 29 cards, about 10 minutes, starts with N3", "Study, 1 card, starts with N3"),
        ("zh-Hans", "学习，29 张卡片，约 10分钟，从「N3」开始", "学习，1 张卡片，从「N3」开始"),
        ("ja", "学習、29 枚、約 10分、「N3」から開始", "学習、1 枚、「N3」から開始"),
    ])
    func spokenStudy(language: String, withTime: String, withoutTime: String) throws {
        let (bundle, locale) = try strings(language)
        func spoken(_ summary: TodaySummary) -> String {
            TodayCopy.spokenStudy(summary, startingWith: "N3", bundle: bundle, locale: locale)
        }
        #expect(spoken(summary(new: 15, due: 14, minutes: 10)) == withTime)
        #expect(spoken(summary(new: 1)) == withoutTime)
    }

    @Test("VoiceOver reads the strip in whole words, and what was studied once something was")
    func spokenStrip() throws {
        let (bundle, locale) = try strings("en")
        func spoken(_ summary: TodaySummary) -> String { TodayCopy.spoken(summary, bundle: bundle, locale: locale) }

        #expect(spoken(summary(new: 12, learning: 4, due: 20, studied: 9, minutes: 14))
            == "36 cards left, about 14 minutes. 12 new, 4 learning, 20 due. 9 studied.")
        #expect(spoken(summary(new: 1, minutes: 157))
            == "1 card left, about 2 hours, 37 minutes. 1 new, 0 learning, 0 due.")
    }
}
