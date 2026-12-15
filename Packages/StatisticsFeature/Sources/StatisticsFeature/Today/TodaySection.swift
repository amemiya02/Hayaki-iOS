import HayakiAppearance
import SwiftUI

/// Today's studying on the Statistics screen: four tiles, then the details
/// behind them, folded away so the charts stay near.
struct TodayOverview: View {
    let graphs: StatisticsGraphs
    /// Tiles side by side before the next row.
    let tilesPerRow: Int
    @Environment(\.hayakiTheme) private var theme

    var body: some View {
        let today = graphs.today
        VStack(alignment: .leading, spacing: 8) {
            Text("Today", bundle: .module)
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 4)
            TodayTiles(today: today, daysStudied: graphs.daysStudied, tilesPerRow: tilesPerRow)
            if !today.isEmpty {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 12) {
                        TodayDetails(today: today)
                    }
                    .padding(.top, 12)
                } label: {
                    Text("Details", bundle: .module, comment: "Today in Statistics: opens the figures behind the tiles.")
                }
                // The accent alone never marks a control, and this one has its chevron.
                .tint(SemanticColor.secondaryInk)
                .foregroundStyle(.primary, SemanticColor.secondaryInk)
                .padding(16)
                .background(theme.surface, in: .rect(cornerRadius: 20, style: .continuous))
                .accessibilityIdentifier("today-details")
            }
        }
    }
}

/// Today's studying as a page of the PDF report, details open.
struct TodaySection: View {
    let graphs: StatisticsGraphs

    var body: some View {
        let today = graphs.today
        Section {
            TodayTiles(today: today, daysStudied: graphs.daysStudied, tilesPerRow: 4)
            if today.isEmpty {
                Text("No cards have been studied today.", bundle: .module)
                    .font(.callout)
                    .foregroundStyle(SemanticColor.secondaryInk)
            } else {
                TodayDetails(today: today)
            }
        } header: {
            StatisticsCardHeader(title: Text("Today", bundle: .module))
        }
    }
}

/// Reviews, time, correct answers and days studied, each a large number with
/// its name under it.
private struct TodayTiles: View {
    let today: TodaySummary
    let daysStudied: DaysStudied
    let tilesPerRow: Int
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private enum Tile: CaseIterable {
        case reviews, time, correct, daysStudied
    }

    var body: some View {
        let perRow = dynamicTypeSize.isAccessibilitySize ? 1 : tilesPerRow
        let tiles = Tile.allCases
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(Array(stride(from: 0, to: tiles.count, by: perRow)), id: \.self) { start in
                GridRow {
                    ForEach(tiles[start..<min(start + perRow, tiles.count)], id: \.self, content: tile)
                }
            }
        }
    }

    @ViewBuilder
    private func tile(_ tile: Tile) -> some View {
        switch tile {
        case .reviews:
            TodayTile(label: Text("Reviews", bundle: .module)) {
                Text(today.reviews, format: .number)
            }
        case .time:
            TodayTile(
                label: Text("Time", bundle: .module),
                unit: Text("min", bundle: .module, comment: "Unit after a number of minutes in the Today card.")
            ) {
                Text(Int((Double(today.time.components.seconds) / 60).rounded()), format: .number)
            }
        case .correct:
            TodayTile(label: Text("Correct", bundle: .module)) {
                if let correct = today.correctFraction {
                    Text(correct, format: .percent.precision(.fractionLength(0)))
                } else {
                    Text(verbatim: "–")
                }
            }
        case .daysStudied:
            TodayTile(
                label: Text("Days studied", bundle: .module, comment: "Today in Statistics: under the number of days with reviews in the last 30 days.")
            ) {
                Text(verbatim: daysStudied.text())
            }
            .accessibilityIdentifier("days-studied")
        }
    }
}

/// One of today's large numbers, with its label under it. The unit is a
/// separate, smaller `Text` beside the number.
private struct TodayTile<Value: View>: View {
    let label: Text
    var unit: Text?
    @ViewBuilder let value: () -> Value
    @Environment(\.hayakiTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                value()
                    .font(.title.weight(.semibold))
                    .hayakiNumeric()
                if let unit {
                    unit
                        .font(.subheadline)
                        .foregroundStyle(SemanticColor.secondaryInk)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            label
                .font(.footnote)
                .foregroundStyle(SemanticColor.secondaryInk)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.surface, in: .rect(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The figures behind the tiles, one labelled row each.
private struct TodayDetails: View {
    let today: TodaySummary

    var body: some View {
        if let average = today.averageTime {
            LabeledContent {
                Text(average.formatted(Self.durationStyle))
            } label: {
                Text("Average per Review", bundle: .module)
            }
        }
        LabeledContent {
            Text(today.againCount, format: .number)
        } label: {
            Text("Again", bundle: .module)
        }
        if let matureCorrect = today.matureCorrectFraction {
            LabeledContent {
                Text("\(today.matureCorrect, format: .number) of \(today.matureReviews, format: .number) (\(matureCorrect, format: .percent.precision(.fractionLength(0))))", bundle: .module)
            } label: {
                Text("Mature Cards Correct", bundle: .module)
            }
        }
        Divider()
        Text("By Kind", bundle: .module)
            .font(.subheadline.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
        ForEach(today.byKind) { entry in
            LabeledContent {
                Text(entry.count, format: .number)
                    .monospacedDigit()
            } label: {
                Text(entry.kind.title)
            }
        }
    }

    private static let durationStyle = Duration.UnitsFormatStyle(
        allowedUnits: [.hours, .minutes, .seconds],
        width: .abbreviated,
        maximumUnitCount: 2
    )
}
