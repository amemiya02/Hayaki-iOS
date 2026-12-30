import AnkiProto
import AppKit
@testable import DecksFeature
import Foundation
import SwiftUI
import Testing

@MainActor
@Suite("Count columns of the deck list")
struct DeckColumnsTests {
    private func deck(_ new: UInt32, _ learning: UInt32, _ due: UInt32, children: [Anki_Decks_DeckTreeNode] = []) -> Anki_Decks_DeckTreeNode {
        .with {
            $0.newCount = new
            $0.learnCount = learning
            $0.reviewCount = due
            $0.children = children
            $0.collapsed = true
        }
    }

    @Test("A column is as wide as its heading or its longest count needs, and never narrower than 28 pt")
    func width() {
        #expect(DeckColumns.width(heading: 10, count: 10) == 28)
        #expect(DeckColumns.width(heading: 40.6, count: 10) == 41)
        #expect(DeckColumns.width(heading: 24, count: 47.2) == 60)
    }

    @Test("The longest counts include the decks inside a collapsed one, so opening it moves no column")
    func longestCounts() {
        let decks = [deck(4, 0, 200), deck(20, 1, 9, children: [deck(3, 12, 1320), deck(0, 0, 0)])].map { DeckNode($0) }
        #expect(DeckColumns.longestCounts(in: decks) == DeckCounts(new: 20, learning: 12, due: 1320))
        #expect(DeckColumns.longestCounts(in: []) == DeckCounts(new: 0, learning: 0, due: 0))
    }

    @Test("Headings and counts fit their columns as they are drawn, clear of the column before", arguments: ["en", "zh-Hans", "ja"])
    func drawnTextFits(language: String) throws {
        let url = try #require(Bundle.module.url(forResource: language, withExtension: "lproj"))
        let bundle = try #require(Bundle(url: url))
        func drawn(_ text: Text) -> CGFloat { NSHostingView(rootView: text.fixedSize()).fittingSize.width }

        let counts = DeckCounts(new: 4, learning: 38, due: 12_345)
        let columns = DeckColumns(
            decks: [DeckNode(deck(4, 38, 12_345))], bundle: bundle, locale: Locale(identifier: language),
            fonts: EnvironmentValues().fontResolutionContext
        )
        for (width, key, gap, count) in [
            (columns.new, "deck_column_new", 0, counts.new), (columns.learning, "deck_column_learn", 8, counts.learning),
            (columns.due, "deck_column_due", 8, counts.due),
        ] as [(CGFloat, String, CGFloat, Int)] {
            let heading = drawn(Text(verbatim: bundle.localizedString(forKey: key, value: nil, table: nil)).font(DeckColumns.headingFont))
            // Drawn text is rounded up to the next pixel.
            #expect(heading + gap <= width + 0.5, "\(key): \(heading) in \(width)")
            let number = drawn(Text(count, format: .number).font(DeckColumns.countFont))
            #expect(number + 12 <= width + 0.5, "\(count): \(number) in \(width)")
        }
        // As narrow as they can be: the short counts leave room for the names.
        #expect(columns.new < columns.due)
    }
}
