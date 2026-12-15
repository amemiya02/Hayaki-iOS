import HayakiAppearance
import SwiftUI

/// The header of a statistics block: its title, under it a one-line
/// plain-language reading of the chart, such as "About 85 cards a day are due
/// over the next 7 days", and the chart's options in a `⋯` menu.
struct StatisticsCardHeader<Options: View>: View {
    private let title: Text
    private let reading: Text?
    private let showsOptions: Bool
    private let options: Options
    /// The PDF report shows the same header, without controls.
    @Environment(\.statisticsReportPeriod) private var reportPeriod

    /// - Parameter showsOptions: False while none of `options` would change
    ///   what the chart shows, such as a running total of nothing.
    init(title: Text, reading: Text? = nil, showsOptions: Bool = true, @ViewBuilder options: () -> Options) {
        self.title = title
        self.reading = reading
        self.showsOptions = showsOptions
        self.options = options()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                title
                    .accessibilityAddTraits(.isHeader)
                if let reading {
                    reading
                        .font(.subheadline)
                        .fontWeight(.regular)
                        .foregroundStyle(SemanticColor.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if showsOptions, reportPeriod == nil {
                Menu {
                    options
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body)
                        .foregroundStyle(SemanticColor.secondaryInk)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .accessibilityLabel(Text("\(title) Options", bundle: .module, comment: "VoiceOver label of a chart's menu in Statistics: the chart's name, then Options."))
                // 44 points to tap, without pushing the title down.
                .padding(.vertical, -11)
                .padding(.trailing, -12)
            }
        }
    }
}

extension StatisticsCardHeader where Options == EmptyView {
    init(title: Text, reading: Text? = nil) {
        self.init(title: title, reading: reading, showsOptions: false) { EmptyView() }
    }
}

/// One block of the Statistics screen drawn as a rounded card: the section's
/// header, then its rows with a full-width separator between them.
///
/// The blocks stay plain `Section`s, so the PDF report can lay out the same
/// views; the screen turns each one into a card with `ForEach(sections:)`.
struct StatisticsCard: View {
    let section: SectionConfiguration
    @Environment(\.hayakiTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            section.header
                .font(.headline)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(section.content) { row in
                    if row.id != section.content.first?.id {
                        Divider()
                    }
                    row
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                }
            }
            section.footer
                .font(.footnote)
                .foregroundStyle(SemanticColor.secondaryInk)
        }
        // The values of labelled rows, which the system draws as secondary.
        .foregroundStyle(.primary, SemanticColor.secondaryInk)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(theme.surface, in: .rect(cornerRadius: 20, style: .continuous))
    }
}
