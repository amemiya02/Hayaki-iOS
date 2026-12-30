import HayakiAppearance
import SwiftUI

struct ForecastSection: View {
    let graphs: StatisticsGraphs
    @Environment(\.statisticsReportPeriod) private var reportPeriod
    @Environment(\.locale) private var locale
    private var displayedPeriod: StatisticsPeriod { reportPeriod ?? graphs.period }
    @Binding var includeBacklog: Bool
    @State private var showCumulative = false
    @State private var position: Double?

    var body: some View {
        let forecast = graphs.displaying(displayedPeriod).forecast(includeBacklog: includeBacklog)
        Section {
            if !forecast.days.isEmpty {
                DailyCardCountChart(
                    days: forecast.coming, range: 0...max(forecast.lastDay, 0), overdue: forecast.overdue,
                    cumulative: showCumulative, title: Text("Cards Due", bundle: .module),
                    color: SemanticColor.due.color, position: $position
                )
                summary(forecast)
            }
        } header: {
            StatisticsCardHeader(
                title: Text("Future Due", bundle: .module),
                reading: Text(verbatim: ForecastReading(forecast).text(locale: locale)),
                showsOptions: forecast.hasBacklog || !forecast.days.isEmpty
            ) {
                if forecast.hasBacklog {
                    Toggle(isOn: $includeBacklog) { Text("Show Backlog", bundle: .module) }
                }
                if !forecast.days.isEmpty {
                    Toggle(isOn: $showCumulative) { Text("Running Total", bundle: .module) }
                }
            }
        }
        .onChange(of: graphs.period) { position = nil }
        .onChange(of: includeBacklog) { position = nil }
    }

    @ViewBuilder
    private func summary(_ forecast: DueForecast) -> some View {
        LabeledContent {
            Text(forecast.total, format: .number)
        } label: {
            Text("Total", bundle: .module)
        }
        if forecast.overdue > 0 {
            LabeledContent {
                Text(forecast.overdue, format: .number)
            } label: {
                Text("Overdue", bundle: .module)
            }
        }
        LabeledContent {
            Text(forecast.averagePerDay, format: .number.precision(.fractionLength(0...1)))
        } label: {
            Text("Average Due per Day", bundle: .module)
        }
        LabeledContent {
            Text(forecast.tomorrow, format: .number)
        } label: {
            Text("Due Tomorrow", bundle: .module)
        }
        LabeledContent {
            Text(forecast.dailyLoad, format: .number)
        } label: {
            Text("Daily Load", bundle: .module)
        }
    }
}
