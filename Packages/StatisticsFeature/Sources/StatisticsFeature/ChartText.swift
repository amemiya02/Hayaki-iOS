import Charts
import HayakiAppearance
import SwiftUI

/// The text of a chart in secondary ink. The system draws it in a grey that is
/// only 3.4:1 on a card, and takes no other colour from the chart around it.
extension View {
    /// Both axes as the system draws them, with their numbers in ink.
    func inkChartAxes() -> some View {
        inkChartXAxis().chartYAxis { inkYAxisMarks() }
    }

    func inkChartXAxis() -> some View {
        chartXAxis {
            AxisMarks {
                AxisGridLine()
                AxisTick()
                AxisValueLabel().foregroundStyle(SemanticColor.secondaryInk)
            }
        }
    }
}

/// Like the system's own, a vertical axis has no ticks: they would run into
/// its numbers.
@AxisContentBuilder
func inkYAxisMarks(position: AxisMarkPosition = .automatic) -> some AxisContent {
    AxisMarks(position: position) {
        AxisGridLine()
        AxisValueLabel().foregroundStyle(SemanticColor.secondaryInk)
    }
}

/// What each colour of a chart stands for: a dot and a name, on as few lines
/// as they fit.
struct InkChartLegend: View {
    let entries: [(title: String, color: Color)]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            rows(of: entries.count)
            rows(of: 3)
            rows(of: 2)
            rows(of: 1)
        }
        .font(.caption)
        .foregroundStyle(SemanticColor.secondaryInk)
    }

    private func rows(of count: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(stride(from: 0, to: entries.count, by: max(count, 1))), id: \.self) { start in
                HStack(spacing: 8) {
                    ForEach(start..<min(start + max(count, 1), entries.count), id: \.self) { index in
                        HStack(spacing: 4) {
                            Circle().fill(entries[index].color).frame(width: 8, height: 8)
                            Text(verbatim: entries[index].title)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .fixedSize()
    }
}
