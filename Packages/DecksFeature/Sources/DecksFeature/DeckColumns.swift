import CoreText
import SwiftUI

/// The widths of the deck list's count columns: as narrow as the headings and
/// the longest count allow, so the names get the rest. Worked out once for
/// the list and handed to the headings, their pinned copy and the rows: a row
/// that measured itself would redraw the list as it scrolls.
struct DeckColumns: Equatable {
    let new: CGFloat
    let learning: CGFloat
    let due: CGFloat

    static let headingFont = Font.footnote
    static let countFont = Font.body.monospacedDigit()

    init(decks: [DeckNode], bundle: Bundle = .module, locale: Locale, fonts: Font.Context) {
        let longest = Self.longestCounts(in: decks)
        func column(_ heading: String, headingGap: CGFloat = 8, _ count: Int) -> CGFloat {
            Self.width(
                heading: headingGap + Self.width(of: heading, in: Self.headingFont.resolve(in: fonts)),
                count: Self.width(of: count.formatted(.number.locale(locale)), in: Self.countFont.resolve(in: fonts))
            )
        }
        // No heading comes before the first one.
        new = column(String(localized: "deck_column_new", bundle: bundle, locale: locale), headingGap: 0, longest.new)
        learning = column(String(localized: "deck_column_learn", bundle: bundle, locale: locale), longest.learning)
        due = column(String(localized: "deck_column_due", bundle: bundle, locale: locale), longest.due)
    }

    /// A column that holds its heading, with the gap before it, and its
    /// longest count, clear of the column or the name before.
    static func width(heading: CGFloat, count: CGFloat) -> CGFloat {
        max(28, heading, count + 12).rounded(.up)
    }

    /// The highest count of each kind, which is also the longest: the digits
    /// have one width. Decks inside a collapsed one count too, so the columns
    /// stay where they are when it opens.
    static func longestCounts(in decks: [DeckNode]) -> DeckCounts {
        decks.reduce(DeckCounts(new: 0, learning: 0, due: 0)) { longest, deck in
            let below = longestCounts(in: deck.children)
            return DeckCounts(
                new: max(longest.new, deck.counts.new, below.new),
                learning: max(longest.learning, deck.counts.learning, below.learning),
                due: max(longest.due, deck.counts.due, below.due)
            )
        }
    }

    private static func width(of text: String, in font: Font.Resolved) -> CGFloat {
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font.ctFont])
        )
        return CTLineGetTypographicBounds(line, nil, nil, nil)
    }
}

/// A deck's name with its counts beside it, at the trailing edge. Where they
/// would leave too little of the name to read, they stand under it, still in
/// their columns: the counts have fixed widths, so the name alone would give
/// way, down to nothing. Decided as the row is laid out, with nothing kept:
/// scrolling does not redraw the list.
struct NameAndCounts: Layout {
    /// What a name needs beside the counts, unless all of it fits in less.
    let minimumNameWidth: CGFloat

    private static let lineSpacing: CGFloat = 4

    private struct Arrangement {
        let isBeside: Bool
        let name: CGSize
        let counts: CGSize
    }

    /// `subviews` are the name, then the counts.
    private func arrange(_ subviews: Subviews, width: CGFloat) -> Arrangement {
        let wholeName = subviews[0].sizeThatFits(.unspecified)
        let counts = subviews[1].sizeThatFits(.unspecified)
        let room = width - counts.width
        let isBeside = room >= min(wholeName.width, minimumNameWidth)
        let nameWidth = isBeside ? room : width
        let name = nameWidth >= wholeName.width
            ? wholeName : subviews[0].sizeThatFits(ProposedViewSize(width: nameWidth, height: nil))
        return Arrangement(isBeside: isBeside, name: name, counts: counts)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let row = arrange(subviews, width: proposal.width ?? .infinity)
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? row.name.width + row.counts.width
        let height = row.isBeside ? max(row.name.height, row.counts.height) : row.name.height + Self.lineSpacing + row.counts.height
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let row = arrange(subviews, width: bounds.width)
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: row.isBeside ? bounds.midY : bounds.minY),
            anchor: row.isBeside ? .leading : .topLeading, proposal: ProposedViewSize(row.name)
        )
        subviews[1].place(
            at: CGPoint(x: bounds.maxX, y: row.isBeside ? bounds.midY : bounds.maxY),
            anchor: row.isBeside ? .trailing : .bottomTrailing, proposal: ProposedViewSize(row.counts)
        )
    }
}
