import HayakiAppearance
import SwiftUI

/// A table of the share of reviews passed: a row for each window of time, a
/// column for each kind of card. The report, and a card too narrow for the
/// table at the text size, have one labelled row for each number instead.
struct TrueRetentionSection: View {
    let retention: [TrueRetention]
    @Environment(\.statisticsReportPeriod) private var reportPeriod
    /// The rows opened to show the reviews behind Young and Mature.
    @State private var openWindows: Set<TrueRetention.Window> = []

    private enum Column: CaseIterable {
        case young, mature, all

        func result(in row: TrueRetention) -> TrueRetention.Result {
            switch self {
            case .young: row.young
            case .mature: row.mature
            case .all: row.combined
            }
        }

        var title: String {
            switch self {
            case .young: String(localized: "Young", bundle: .module)
            case .mature: String(localized: "Mature", bundle: .module)
            case .all: String(localized: "All", bundle: .module)
            }
        }
    }

    var body: some View {
        Section {
            if reportPeriod != nil {
                ForEach(retention, id: \.window) { row in
                    block(row)
                }
            } else if retention.allSatisfy({ $0.combined.total == 0 }) {
                Text("No reviews", bundle: .module)
                    .foregroundStyle(SemanticColor.secondaryInk)
            } else {
                // The table is as wide as its longest name or count on one line,
                // so none of them is ever broken to make room for the columns.
                ViewThatFits(in: .horizontal) {
                    table
                    blocks
                }
            }
        } header: {
            StatisticsCardHeader(title: Text("True Retention", bundle: .module), reading: reading)
        } footer: {
            Text("True retention measures correct answers on cards with review intervals of at least one day.", bundle: .module)
        }
    }

    /// The retention over the last month, or the longest window with reviews.
    private var reading: Text? {
        let withReviews = retention.filter { $0.combined.rate != nil }
        guard let row = withReviews.first(where: { $0.window == .month }) ?? withReviews.last,
              let rate = row.combined.rate else { return nil }
        return Text(
            "\(rate, format: .percent.precision(.fractionLength(0))) of reviews passed (\(row.window.title))",
            bundle: .module,
            comment: "True Retention card reading: the share of passed reviews and the window, e.g. \"90% of reviews passed (Last Month)\"."
        )
    }

    private func windowTitle(_ row: TrueRetention) -> some View {
        Text(row.window.title)
            .font(.subheadline.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
    }

    // The table

    /// One view for the whole table, so its rows can share their columns.
    private var table: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                ForEach(Column.allCases, id: \.self) { column in
                    Text(column.title)
                        .columnWidth()
                }
            }
            .font(.footnote)
            .foregroundStyle(SemanticColor.secondaryInk)
            .accessibilityHidden(true)
            .padding(.bottom, 8)
            ForEach(retention, id: \.window) { row in
                Divider()
                tableRow(row)
            }
        }
    }

    @ViewBuilder
    private func tableRow(_ row: TrueRetention) -> some View {
        if row.combined.total > 0 {
            Button {
                openWindows.formSymmetricDifference([row.window])
            } label: {
                cells(row, isOpen: openWindows.contains(row.window))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(row.window.title)
            .accessibilityValue(spoken(row))
        } else {
            cells(row, isOpen: false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.window.title)
                .accessibilityValue(Text("No reviews", bundle: .module))
        }
    }

    private func cells(_ row: TrueRetention, isOpen: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(row.window.title)
                            .font(.subheadline)
                        if row.combined.total > 0 {
                            Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(SemanticColor.tertiaryInk)
                        }
                    }
                    if row.combined.total > 0 {
                        count(row.combined)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(Column.allCases, id: \.self) { column in
                    rate(column.result(in: row).rate)
                        .fontWeight(column == .all ? .semibold : .regular)
                        .columnWidth()
                }
            }
            if isOpen {
                ForEach([Column.young, .mature], id: \.self) { column in
                    HStack(spacing: 8) {
                        Text(column.title)
                            .foregroundStyle(SemanticColor.secondaryInk)
                        Spacer(minLength: 0)
                        count(column.result(in: row))
                    }
                    .font(.footnote)
                }
            }
        }
        .padding(.vertical, 8)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }

    private func rate(_ rate: Double?) -> some View {
        Group {
            if let rate {
                Text(rate, format: .percent.precision(.fractionLength(1)))
            } else {
                Text(verbatim: "–")
                    .foregroundStyle(SemanticColor.tertiaryInk)
            }
        }
        .font(.subheadline)
        .monospacedDigit()
    }

    /// "235 of 255"
    private func count(_ result: TrueRetention.Result) -> some View {
        Text("\(result.passed, format: .number) of \(result.total, format: .number)", bundle: .module)
            .font(.footnote)
            .foregroundStyle(SemanticColor.secondaryInk)
            .monospacedDigit()
    }

    /// Everything a row and its opened lines show.
    private func spoken(_ row: TrueRetention) -> Text {
        Text(verbatim: Column.allCases.map { column in
            let result = column.result(in: row)
            guard let rate = result.rate else {
                return "\(column.title): " + String(localized: "No reviews", bundle: .module)
            }
            return "\(column.title): " + String(
                localized: "\(result.passed, format: .number) of \(result.total, format: .number) (\(rate, format: .percent.precision(.fractionLength(1))))",
                bundle: .module
            )
        }.formatted(.list(type: .and, width: .narrow)))
    }

    // One row for each number

    /// Every window's numbers on the screen, separated like the rows of a card.
    private var blocks: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(retention, id: \.window) { row in
                if row.window != retention.first?.window {
                    Divider()
                }
                if row.combined.total > 0 {
                    block(row)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        windowTitle(row)
                        Text("No reviews", bundle: .module)
                            .font(.callout)
                            .foregroundStyle(SemanticColor.tertiaryInk)
                    }
                }
            }
        }
    }

    private func block(_ row: TrueRetention) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            windowTitle(row)
            resultRow(row.young, label: Text("Young", bundle: .module))
            resultRow(row.mature, label: Text("Mature", bundle: .module))
            resultRow(row.combined, label: Text("All Cards", bundle: .module))
        }
    }

    private func resultRow(_ result: TrueRetention.Result, label: Text) -> some View {
        LabeledContent {
            if let rate = result.rate {
                Text("\(result.passed, format: .number) of \(result.total, format: .number) (\(rate, format: .percent.precision(.fractionLength(1))))", bundle: .module)
                    .monospacedDigit()
            } else {
                Text("No reviews", bundle: .module)
            }
        } label: {
            label
        }
        .font(.callout)
    }
}

private extension View {
    /// The width of a column of percentages, up to "100.0%".
    func columnWidth() -> some View { modifier(ColumnWidth()) }
}

private struct ColumnWidth: ViewModifier {
    @ScaledMetric(relativeTo: .subheadline) private var width = 58.0

    func body(content: Content) -> some View {
        content
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: width, alignment: .trailing)
    }
}
