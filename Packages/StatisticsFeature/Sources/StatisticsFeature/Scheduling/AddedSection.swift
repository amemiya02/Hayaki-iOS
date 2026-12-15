import HayakiAppearance
import SwiftUI

struct AddedSection: View {
    let graphs: StatisticsGraphs
    @Environment(\.statisticsReportPeriod) private var reportPeriod
    private var displayedPeriod: StatisticsPeriod { reportPeriod ?? graphs.period }
    @State private var showCumulative = false
    @State private var position: Double?

    var body: some View {
        let days = graphs.displaying(displayedPeriod).addedDays
        let earliest = displayedPeriod == .allTime
            ? min(days.first?.offset ?? 0, 0)
            : -displayedPeriod.latestForecastDay
        let total = days.reduce(0) { $0 + $1.count }

        Section {
            if days.isEmpty {
                Text("No cards were added in this period.", bundle: .module)
                    .foregroundStyle(SemanticColor.secondaryInk)
            } else {
                results(days: days, earliest: earliest, total: total)
            }
        } header: {
            StatisticsCardHeader(
                title: Text("Added", bundle: .module),
                reading: reading(total: total, days: max(1, -earliest)),
                showsOptions: !days.isEmpty
            ) {
                Toggle(isOn: $showCumulative) { Text("Running Total", bundle: .module) }
            }
        }
        .onChange(of: graphs.period) { position = nil }
    }

    private func reading(total: Int, days: Int) -> Text? {
        let average = Int((Double(total) / Double(days)).rounded())
        // Never "about 0 per day".
        return if total == 0 {
            nil
        } else if average == 0 {
            Text("\(total) cards added", bundle: .module, comment: "Added card reading when less than one card was added a day: the cards added in the period.")
        } else {
            Text(
                "\(total) cards added, about \(average) per day",
                bundle: .module,
                comment: "Added card reading: cards added in the period, and the average per day."
            )
        }
    }

    @ViewBuilder
    private func results(days: [DailyCardCount], earliest: Int, total: Int) -> some View {
        DailyCardCountChart(
            days: days, range: earliest...1, cumulative: showCumulative,
            title: Text("Cards Added", bundle: .module),
            color: SemanticColor.new.color, initialDay: DailyChartScrolling.firstVisibleDay(endingAt: 1),
            position: $position
        )
        LabeledContent {
            Text(total, format: .number)
        } label: {
            Text("Total", bundle: .module)
        }
        LabeledContent {
            Text(Double(total) / Double(max(1, -earliest)), format: .number.precision(.fractionLength(0...1)))
        } label: {
            Text("Average Added per Day", bundle: .module)
        }
    }
}
