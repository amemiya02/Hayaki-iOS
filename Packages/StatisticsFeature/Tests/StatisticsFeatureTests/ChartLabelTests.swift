import Foundation
@testable import StatisticsFeature
import Testing

/// What the charts name.
@Suite("Chart labels")
struct ChartLabelTests {
    @Test("Days are named at both ends of the past and at round numbers between, with room for each name")
    func dayTicks() {
        #expect(DayTicks.days(in: -30...0, shown: 31) == [-30, -21, -14, -7, 0])
        #expect(DayTicks.days(in: -31...1, shown: 33) == [-31, -21, -14, -7, 0])
        #expect(DayTicks.days(in: -89...0, shown: 90) == [-89, -60, -30, 0])
        #expect(DayTicks.days(in: 0...31, shown: 32) == [0, 7, 14, 21, 28])
        // A number starts at its day, so the last day has no room for one.
        #expect(DayTicks.days(in: 0...90, shown: 91) == [0, 30, 60])
        // Scrolled, a year keeps months; the report shows all of it at once.
        #expect(DayTicks.days(in: 0...365, shown: 92) == Array(stride(from: 0, through: 330, by: 30)))
        #expect(DayTicks.days(in: 0...365, shown: 366) == [0, 90, 180, 270])
        #expect(DayTicks.days(in: 0...0, shown: 1) == [0])
        #expect(DayTicks.days(in: -3...0, shown: 4) == [-3, -1, 0])
        // Larger text needs more room.
        #expect(DayTicks.days(in: -30...0, shown: 31, textScale: 2.7) == [-30, 0])
        #expect(DayTicks.days(in: 0...31, shown: 32, textScale: 2.7) == [0, 14])
    }
}
