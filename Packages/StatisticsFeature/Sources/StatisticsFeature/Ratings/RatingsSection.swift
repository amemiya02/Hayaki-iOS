import Charts
import HayakiAppearance
import SwiftUI

/// A bar chart of how often each rating was chosen in the period, stacked by
/// the kind of card reviewed, with each kind's share of correct reviews below.
struct RatingsSection: View {
    let graphs: StatisticsGraphs
    @Environment(\.statisticsReportPeriod) private var reportPeriod
    private var displayedPeriod: StatisticsPeriod { reportPeriod ?? graphs.period }
    @State private var selectedRating: String?
    private var ratings: RatingCounts { graphs.displaying(displayedPeriod).ratings }

    var body: some View {
        Section {
            if ratings.isEmpty {
                Text("No reviews in this period.", bundle: .module)
                    .foregroundStyle(SemanticColor.secondaryInk)
            } else {
                results
            }
        } header: {
            StatisticsCardHeader(
                title: Text("Ratings", bundle: .module),
                reading: ratings.isEmpty ? nil : Text(
                    "\(1 - ratings.fraction(.again), format: .percent.precision(.fractionLength(0))) of your answers were correct",
                    bundle: .module,
                    comment: "Ratings card reading: the share of reviews not rated Again (correct answers)."
                )
            )
        }
        .onChange(of: graphs.period) { selectedRating = nil }
    }

    @ViewBuilder
    private var results: some View {
        Chart {
            ForEach(ratings.entries.filter { $0.count > 0 }) { entry in
                BarMark(
                    x: .value(Text("Rating", bundle: .module), entry.rating.title),
                    y: .value(Text("Reviews", bundle: .module), entry.count)
                )
                .foregroundStyle(by: .value(Text("Card", bundle: .module), entry.kind.title))
                .accessibilityLabel(Text("\(entry.rating.title), \(entry.kind.title)", bundle: .module))
                .accessibilityValue(Text(reviewsText(entry.count)))
            }
            if let selectedRating, let rating = Rating.allCases.first(where: { $0.title == selectedRating }) {
                RuleMark(x: .value(Text("Rating", bundle: .module), selectedRating))
                    .foregroundStyle(.secondary.opacity(0.3))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .accessibilityHidden(true)
                    .annotation(position: .top, spacing: 4, overflowResolution: calloutOverflow) {
                        callout(rating)
                    }
            }
        }
        .chartXScale(domain: Rating.allCases.map(\.title))
        .chartForegroundStyleScale(
            domain: ReviewedCardKind.allCases.map(\.title),
            range: ReviewedCardKind.allCases.map(\.color)
        )
        .chartLegend(position: .bottom) {
            InkChartLegend(entries: ReviewedCardKind.allCases.map { ($0.title, $0.color) })
        }
        .inkChartAxes()
        .chartXSelection(value: $selectedRating)
        .frame(height: 220)
        .padding(.vertical, 8)

        ForEach(Rating.allCases, id: \.self) { rating in
            LabeledContent {
                Text(
                    "\(ratings.count(rating), format: .number) (\(ratings.fraction(rating), format: .percent.precision(.fractionLength(0))))",
                    bundle: .module
                )
                .monospacedDigit()
            } label: {
                Text(rating.title)
            }
        }
        ForEach(ReviewedCardKind.allCases, id: \.self) { kind in
            if let correct = ratings.correctFraction(of: kind) {
                LabeledContent {
                    Text("\(correct, format: .percent.precision(.fractionLength(0))) of \(ratings.reviews(of: kind), format: .number)", bundle: .module)
                        .monospacedDigit()
                } label: {
                    Text("\(kind.title) Correct", bundle: .module)
                }
            }
        }
    }

    private func callout(_ rating: Rating) -> some View {
        ChartCallout(
            title: Text(rating.title),
            value: Text("\(ratings.count(rating)) reviews", bundle: .module),
            details: ReviewedCardKind.allCases.compactMap { kind in
                let count = ratings.count(rating, for: kind)
                return count > 0 ? (Text(kind.title), Text(count, format: .number)) : nil
            }
        )
    }

    private func reviewsText(_ count: Int) -> String {
        String(localized: "\(count) reviews", bundle: .module, comment: "VoiceOver value of a ratings bar: how many reviews it stands for.")
    }
}

extension ReviewedCardKind {
    /// The same colours as the card counts chart uses for these states.
    var color: Color {
        switch self {
        case .learning: CardState.learning.color
        case .young: CardState.young.color
        case .mature: CardState.mature.color
        }
    }
}
