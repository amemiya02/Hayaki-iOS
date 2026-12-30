import Foundation
import PDFKit
@testable import StatisticsFeature
import SwiftUI
import Testing

@MainActor
@Suite("True Retention")
struct TrueRetentionTests {
    private let retention = [
        TrueRetention(
            window: .yesterday,
            young: TrueRetention.Result(passed: 212, failed: 19),
            mature: TrueRetention.Result(passed: 98, failed: 13)
        ),
        TrueRetention(
            window: .month,
            young: TrueRetention.Result(passed: 7_310, failed: 677),
            mature: TrueRetention.Result(passed: 2_713, failed: 272)
        ),
    ]

    /// The words of the card on the screen when it is `width` wide, with every run of white space as one space.
    private func words(width: CGFloat) throws -> String {
        let card = ForEach(sections: TrueRetentionSection(retention: retention)) { StatisticsCard(section: $0) }
            .frame(width: width)
            .environment(\.locale, Locale(identifier: "en"))
        let data = NSMutableData()
        ImageRenderer(content: card).render { size, draw in
            var page = CGRect(origin: .zero, size: size)
            guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &page, nil) else { return }
            context.beginPDFPage(nil)
            draw(context)
            context.endPDFPage()
            context.closePDF()
        }
        let text = try #require(PDFDocument(data: data as Data)?.page(at: 0)?.string)
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    @Test("No name and no number is broken in a card of any width", arguments: [240.0, 260, 280, 300, 320, 360, 400])
    func unbroken(width: Double) throws {
        let words = try words(width: width)
        #expect(words.contains("Yesterday"))
        #expect(words.contains("Last Month"))
        #expect(words.contains("310 of 342"))
        #expect(words.contains("10,023 of 10,972"))
    }

    @Test("A card with room has the table, a narrow one a labelled row for each number")
    func layouts() throws {
        let table = try words(width: 360)
        #expect(table.contains("Young Mature All"))
        #expect(!table.contains("All Cards"))
        let rows = try words(width: 260)
        #expect(!rows.contains("Young Mature All"))
        #expect(rows.contains("All Cards") && rows.contains("7,310 of 7,987"))
    }
}
