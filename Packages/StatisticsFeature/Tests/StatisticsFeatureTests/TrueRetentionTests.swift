import Foundation
@testable import StatisticsFeature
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

    private func words(width: CGFloat) throws -> String {
        try cardWords(TrueRetentionSection(retention: retention), width: width)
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
