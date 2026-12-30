import HayakiAppearance
import SwiftUI

/// Today above the deck list, in three short lines: how many cards are left
/// and about how long they take, a bar of today's work, and the counts with
/// their words. Once nothing is left it says when cards come back.
struct TodayStrip: View {
    let summary: TodaySummary

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(TodayCopy.headline(summary))
                .font(.body)
                .monospacedDigit()
                .contentTransition(.numericText())
                .fixedSize(horizontal: false, vertical: true)
            TodayBar(summary: summary)
            WrappingRow(spacing: 12, lineSpacing: 4) {
                if let next = summary.next {
                    Text(verbatim: TodayCopy.next(next))
                }
                ForEach(TodayPart.legend(of: summary)) { legendItem($0) }
            }
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(SemanticColor.secondaryInk)
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: TodayCopy.spoken(summary)))
        .accessibilityIdentifier("today-strip")
    }

    /// A count with its word after a dot in the colour of its part of the
    /// bar: the word carries the meaning, so colour is never the only cue. A
    /// queue with nothing left steps back.
    private func legendItem(_ part: TodayPart) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(part.count == 0 ? part.color.opacity(0.4) : part.color)
                .frame(width: 8, height: 8)
            Text(TodayCopy.legend(part))
                .foregroundStyle(part.count == 0 ? SemanticColor.tertiaryInk : SemanticColor.secondaryInk)
        }
        .fixedSize()
    }
}

/// A part of today's work: a segment of the bar, and its count in words below.
struct TodayPart: Identifiable, Equatable {
    enum Kind { case studied, new, learning, due }

    let kind: Kind
    let count: Int

    var id: Kind { kind }

    var color: Color {
        switch kind {
        case .studied: SemanticColor.tertiaryInk.opacity(0.4)
        case .new: SemanticColor.new.color
        case .learning: SemanticColor.learning.color
        case .due: SemanticColor.due.color
        }
    }

    /// What the words name, in the order of the bar: what was studied, once
    /// something was, then every queue while cards are left, also an empty one.
    static func legend(of summary: TodaySummary) -> [TodayPart] {
        let studied = TodayPart(kind: .studied, count: summary.studied)
        let queues = [
            TodayPart(kind: .new, count: summary.counts.new),
            TodayPart(kind: .learning, count: summary.counts.learning),
            TodayPart(kind: .due, count: summary.counts.due),
        ]
        return (studied.count > 0 ? [studied] : []) + (summary.isCaughtUp ? [] : queues)
    }
}

/// Today's work as one 6 pt bar: what was studied, in a quiet tone, then the
/// new, learning and due cards left in their signal colours. Once nothing is
/// left the studied part fills it.
struct TodayBar: View {
    let summary: TodaySummary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let gap: CGFloat = 2

    var body: some View {
        let segments = TodayPart.legend(of: summary).filter { $0.count > 0 }
        GeometryReader { geometry in
            let widths = Self.widths(of: segments.map(\.count), in: geometry.size.width)
            HStack(spacing: Self.gap) {
                ForEach(Array(zip(segments, widths)), id: \.0.id) { segment, width in
                    Capsule()
                        .fill(segment.color)
                        .frame(width: width)
                }
            }
        }
        .frame(height: 6)
        // Today bar fill: 300 ms, none with Reduce Motion.
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: summary)
        .accessibilityHidden(true)
    }

    /// How wide each segment is, so that together with the gaps they fill
    /// `width`: in proportion to `counts`, but at least 6 pt.
    static func widths(of counts: [Int], in width: CGFloat) -> [CGFloat] {
        var space = max(width - gap * CGFloat(counts.count - 1), 0)
        var total = counts.reduce(0, +)
        let least = min(6, space / CGFloat(max(counts.count, 1)))
        var widths = counts.map { _ in CGFloat.zero }
        // The smallest first: what one is given beyond its share comes off
        // the longer ones.
        for index in counts.indices.sorted(by: { counts[$0] < counts[$1] }) {
            widths[index] = max(least, space * CGFloat(counts[index]) / CGFloat(total))
            space -= widths[index]
            total -= counts[index]
        }
        return widths
    }
}

/// The words of the Today strip and the Study action, shared so the screen
/// and VoiceOver say the same thing.
enum TodayCopy {
    /// Line 1: "36 cards left · about 14 min", or "All caught up".
    static func headline(_ summary: TodaySummary, bundle: Bundle = .module, locale: Locale = .current) -> AttributedString {
        if summary.isCaughtUp {
            var caughtUp = AttributedString(String(localized: "All caught up", bundle: bundle, locale: locale))
            caughtUp[AttributeScopes.SwiftUIAttributes.FontAttribute.self] = .body.weight(.semibold)
            return caughtUp
        }
        var left = AttributedString(String(localized: "\(summary.remaining) cards left", bundle: bundle, locale: locale))
        left[AttributeScopes.SwiftUIAttributes.FontAttribute.self] = .body.weight(.semibold)
        guard let minutes = summary.minutes else { return left }
        let duration = Self.duration(minutes, bundle: bundle, locale: locale)
        var estimate = AttributedString(" · " + String(localized: "about \(duration)", bundle: bundle, locale: locale))
        estimate[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = SemanticColor.secondaryInk
        return left + estimate
    }

    /// Line 3: "12 new", the number in the ink of the text above while there
    /// are any.
    static func legend(_ part: TodayPart, bundle: Bundle = .module, locale: Locale = .current) -> AttributedString {
        let count = part.count
        var text = switch part.kind {
        case .studied:
            AttributedString(localized: "\(count) studied", options: .applyReplacementIndexAttribute, bundle: bundle, locale: locale)
        case .new:
            AttributedString(localized: "\(count) new", options: .applyReplacementIndexAttribute, bundle: bundle, locale: locale)
        case .learning:
            AttributedString(localized: "\(count) learning", options: .applyReplacementIndexAttribute, bundle: bundle, locale: locale)
        case .due:
            AttributedString(localized: "\(count) due", options: .applyReplacementIndexAttribute, bundle: bundle, locale: locale)
        }
        if count > 0 {
            for run in text.runs where run.replacementIndex != nil {
                text[run.range][AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = .primary
            }
        }
        return text
    }

    /// "14 min", and from an hour on "2 hr 37 min".
    static func duration(_ minutes: Int, bundle: Bundle = .module, locale: Locale = .current) -> String {
        guard minutes >= 60 else { return String(localized: "\(minutes) min", bundle: bundle, locale: locale) }
        return Duration.seconds(minutes * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .condensedAbbreviated).locale(locale))
    }

    /// The same for VoiceOver: "14 minutes", "2 hours, 37 minutes".
    private static func spokenDuration(_ minutes: Int, locale: Locale) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide).locale(locale))
    }

    /// "Next card in 8 min", "Next cards tomorrow at 04:00", or between
    /// midnight and the rollover hour "Next cards today at 04:00".
    static func next(_ next: TodaySummary.Next, bundle: Bundle = .module, locale: Locale = .current) -> String {
        func time(_ date: Date) -> String {
            date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(locale))
        }
        switch next {
        case .learning(let seconds):
            let duration = Self.duration((seconds + 59) / 60, bundle: bundle, locale: locale)
            return String(localized: "Next card in \(duration)", bundle: bundle, locale: locale)
        case .today(let date):
            return String(localized: "Next cards today at \(time(date))", bundle: bundle, locale: locale)
        case .tomorrow(let date):
            return String(localized: "Next cards tomorrow at \(time(date))", bundle: bundle, locale: locale)
        }
    }

    /// The strip as VoiceOver reads it: "36 cards left, about 14 minutes.
    /// 12 new, 4 learning, 20 due. 9 studied."
    static func spoken(_ summary: TodaySummary, bundle: Bundle = .module, locale: Locale = .current) -> String {
        var sentences: [String] = []
        if summary.isCaughtUp {
            sentences.append(String(localized: "All caught up.", bundle: bundle, locale: locale))
            if let upcoming = summary.next { sentences.append(Self.next(upcoming, bundle: bundle, locale: locale) + ".") }
        } else {
            if let minutes = summary.minutes {
                let duration = spokenDuration(minutes, locale: locale)
                sentences.append(String(
                    localized: "\(summary.remaining) cards left, about \(duration).", bundle: bundle, locale: locale
                ))
            } else {
                sentences.append(String(localized: "\(summary.remaining) cards left.", bundle: bundle, locale: locale))
            }
            let counts = summary.counts
            sentences.append(String(
                localized: "\(counts.new) new, \(counts.learning) learning, \(counts.due) due.", bundle: bundle, locale: locale
            ))
        }
        if summary.studied > 0 {
            sentences.append(String(localized: "\(summary.studied) studied.", bundle: bundle, locale: locale))
        }
        return sentences.joined(separator: " ")
    }

    /// The Study action's detail: "36 cards · 14 min", or the count alone.
    static func studyDetail(_ summary: TodaySummary, bundle: Bundle = .module, locale: Locale = .current) -> String {
        if let minutes = summary.minutes {
            let duration = Self.duration(minutes, bundle: bundle, locale: locale)
            return String(localized: "\(summary.remaining) cards · \(duration)", bundle: bundle, locale: locale)
        }
        return String(localized: "\(summary.remaining) cards", bundle: bundle, locale: locale)
    }

    /// The Study action as VoiceOver reads it: "Study, 36 cards, about 14
    /// minutes, starts with Japanese".
    static func spokenStudy(
        _ summary: TodaySummary, startingWith deck: String?, bundle: Bundle = .module, locale: Locale = .current
    ) -> String {
        let study = if let minutes = summary.minutes {
            String(
                localized: "Study, \(summary.remaining) cards, about \(spokenDuration(minutes, locale: locale))",
                bundle: bundle, locale: locale
            )
        } else {
            String(localized: "Study, \(summary.remaining) cards", bundle: bundle, locale: locale)
        }
        guard let deck else { return study }
        return String(localized: "\(study), starts with \(deck)", bundle: bundle, locale: locale)
    }
}

/// Lays its subviews out in a row, starting a new line whenever the next one
/// would not fit, like words in a paragraph.
struct WrappingRow: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = arrange(subviews, width: proposal.width ?? .infinity)
        let width = lines.map(\.width).max() ?? 0
        let height = lines.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(lines.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in line.indices {
                let size = fitted(subviews[index], width: bounds.width)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += line.height + lineSpacing
        }
    }

    private struct Line {
        let indices: [Int]
        let width: CGFloat
        let height: CGFloat
    }

    /// A subview at its ideal size, or wrapped to the full width when that
    /// is wider, so a long caption at large text sizes wraps instead of
    /// running off the screen.
    private func fitted(_ subview: LayoutSubview, width: CGFloat) -> CGSize {
        let ideal = subview.sizeThatFits(.unspecified)
        guard width.isFinite, ideal.width > width else { return ideal }
        return subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Line] {
        let sizes = subviews.map { fitted($0, width: width) }
        return Self.lines(of: sizes.map(\.width), spacing: spacing, in: width).map { indices in
            Line(
                indices: indices,
                width: indices.reduce(spacing * CGFloat(indices.count - 1)) { $0 + sizes[$1].width },
                height: indices.map { sizes[$0].height }.max() ?? 0
            )
        }
    }

    /// Which items share a line, in order. The last one does not stand alone
    /// when the line above has more than two and one of them fits beside it.
    static func lines(of widths: [CGFloat], spacing: CGFloat, in width: CGFloat) -> [[Int]] {
        var lines: [[Int]] = []
        var end: CGFloat = 0
        for (index, item) in widths.enumerated() {
            if lines.isEmpty || end + spacing + item > width {
                lines.append([index])
                end = item
            } else {
                lines[lines.count - 1].append(index)
                end += spacing + item
            }
        }
        let last = lines.count - 1
        if last > 0, lines[last].count == 1, lines[last - 1].count > 2,
           widths.suffix(2).reduce(spacing, +) <= width {
            lines[last].insert(lines[last - 1].removeLast(), at: 0)
        }
        return lines
    }
}
