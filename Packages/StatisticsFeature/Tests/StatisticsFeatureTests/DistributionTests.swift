import Foundation
@testable import StatisticsFeature
import Testing

@MainActor
@Suite("Distributions")
struct DistributionTests {
    private func words(_ kind: CardDistribution.Kind, _ counts: [UInt32: UInt32], range: DistributionSection.DistributionRange?) throws -> String {
        try cardWords(DistributionSection(data: CardDistribution(kind: kind, counts: counts), range: range), width: 360)
    }

    /// The learner picks a range for all decks, then a deck whose cards share one value outside it.
    @Test("A range chosen for other cards never hides the only value", arguments: [
        CardDistribution.Kind.intervals, .stability,
    ], [DistributionSection.DistributionRange.month, .middle50, .middle95, .all, nil])
    func onlyValueOutsideRange(kind: CardDistribution.Kind, range: DistributionSection.DistributionRange?) throws {
        let words = try words(kind, [60: 3], range: range)
        #expect(words.contains("All 3 cards have"))
        #expect(words.contains("Median 60 days"))
        #expect(!words.contains("There are no cards in this range."))
    }

    @Test("A chosen range without cards says so when there are other values to choose")
    func emptyRange() throws {
        #expect(try words(.intervals, [60: 1, 90: 2], range: .month).contains("There are no cards in this range."))
        #expect(try !words(.intervals, [60: 1, 90: 2], range: .all).contains("There are no cards in this range."))
    }

    @Test("An axis of counts names 1 and 2, not 1.0 and 2.0", arguments: [UInt32(1), 2, 3])
    func wholeCounts(highest: UInt32) throws {
        let words = try words(.intervals, [5: highest, 15: 1, 25: 1], range: .all)
        #expect(!words.contains(".0"))
        #expect(words.contains("Cards"))
    }
}
