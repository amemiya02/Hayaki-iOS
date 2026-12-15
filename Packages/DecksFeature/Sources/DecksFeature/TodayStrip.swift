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
                if summary.isCaughtUp {
                    if let next = summary.next {
                        Text(verbatim: TodayCopy.next(next))
                    }
                } else {
                    legendItem(summary.counts.new, signal: .new) { String(localized: "\($0) new", bundle: .module) }
                    legendItem(summary.counts.learning, signal: .learning) {
                        String(localized: "\($0) learning", bundle: .module)
                    }
                    legendItem(summary.counts.due, signal: .due) { String(localized: "\($0) due", bundle: .module) }
                }
                Text(verbatim: "· " + String(localized: "\(summary.studied) studied", bundle: .module))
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

    /// A count with its word after a dot in the signal colour: the word
    /// carries the meaning, so colour is never the only cue.
    private func legendItem(_ value: Int, signal: SemanticColor, word: (Int) -> String) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(signal.color)
                .frame(width: 8, height: 8)
            Text(verbatim: word(value))
        }
        .fixedSize()
    }
}

/// Today's work as one 6 pt bar: what was studied, in a quiet tone, then the
/// new, learning and due cards left in their signal colours.
private struct TodayBar: View {
    let summary: TodaySummary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Segment: Identifiable {
        let id: String
        let value: Int
        let color: Color
    }

    private var segments: [Segment] {
        // Nothing left: the bar is full in the studied tone.
        if summary.isCaughtUp {
            return [Segment(id: "studied", value: 1, color: SemanticColor.tertiaryInk.opacity(0.4))]
        }
        return [
            Segment(id: "studied", value: summary.studied, color: SemanticColor.tertiaryInk.opacity(0.4)),
            Segment(id: "new", value: summary.counts.new, color: SemanticColor.new.color),
            Segment(id: "learning", value: summary.counts.learning, color: SemanticColor.learning.color),
            Segment(id: "due", value: summary.counts.due, color: SemanticColor.due.color),
        ].filter { $0.value > 0 }
    }

    var body: some View {
        let segments = segments
        GeometryReader { geometry in
            let total = max(segments.reduce(0) { $0 + $1.value }, 1)
            let gaps = CGFloat(max(segments.count - 1, 0)) * 2
            let usable = max(geometry.size.width - gaps, 0)
            HStack(spacing: 2) {
                ForEach(segments) { segment in
                    Capsule()
                        .fill(segment.color)
                        .frame(width: max(6, usable * CGFloat(segment.value) / CGFloat(total)))
                }
            }
        }
        .frame(height: 6)
        // Today bar fill: 300 ms, none with Reduce Motion.
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: summary)
        .accessibilityHidden(true)
    }
}

/// The words of the Today strip and the Study action, shared so the screen
/// and VoiceOver say the same thing.
enum TodayCopy {
    /// Line 1: "36 cards left · about 14 min", or "All caught up".
    static func headline(_ summary: TodaySummary) -> AttributedString {
        if summary.isCaughtUp {
            var caughtUp = AttributedString(String(localized: "All caught up", bundle: .module))
            caughtUp[AttributeScopes.SwiftUIAttributes.FontAttribute.self] = .body.weight(.semibold)
            return caughtUp
        }
        var left = AttributedString(String(localized: "\(summary.remaining) cards left", bundle: .module))
        left[AttributeScopes.SwiftUIAttributes.FontAttribute.self] = .body.weight(.semibold)
        guard let minutes = summary.minutes else { return left }
        var estimate = AttributedString(" · " + String(localized: "about \(minutes) min", bundle: .module))
        estimate[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = SemanticColor.secondaryInk
        return left + estimate
    }

    /// "Next card in 8 min", "Next cards tomorrow at 04:00", or between
    /// midnight and the rollover hour "Next cards today at 04:00".
    static func next(_ next: TodaySummary.Next, bundle: Bundle = .module, locale: Locale = .current) -> String {
        func time(_ date: Date) -> String {
            date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(locale))
        }
        switch next {
        case .learning(let seconds):
            let minutes = (seconds + 59) / 60
            let duration = Duration.seconds(minutes * 60)
                .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated).locale(locale))
            return String(localized: "Next card in \(duration)", bundle: bundle, locale: locale)
        case .today(let date):
            return String(localized: "Next cards today at \(time(date))", bundle: bundle, locale: locale)
        case .tomorrow(let date):
            return String(localized: "Next cards tomorrow at \(time(date))", bundle: bundle, locale: locale)
        }
    }

    /// The strip as VoiceOver reads it: "36 cards left, about 14 minutes.
    /// 12 new, 4 learning, 20 due. 9 studied."
    static func spoken(_ summary: TodaySummary) -> String {
        var sentences: [String] = []
        if summary.isCaughtUp {
            sentences.append(String(localized: "All caught up.", bundle: .module))
            if let upcoming = summary.next { sentences.append(Self.next(upcoming) + ".") }
        } else {
            if let minutes = summary.minutes {
                sentences.append(String(
                    localized: "\(summary.remaining) cards left, about \(minutes) minutes.", bundle: .module
                ))
            } else {
                sentences.append(String(localized: "\(summary.remaining) cards left.", bundle: .module))
            }
            let counts = summary.counts
            sentences.append(String(
                localized: "\(counts.new) new, \(counts.learning) learning, \(counts.due) due.", bundle: .module
            ))
        }
        sentences.append(String(localized: "\(summary.studied) studied.", bundle: .module))
        return sentences.joined(separator: " ")
    }

    /// The Study action's detail: "36 cards · 14 min", or the count alone.
    static func studyDetail(_ summary: TodaySummary) -> String {
        if let minutes = summary.minutes {
            return String(localized: "\(summary.remaining) cards · \(minutes) min", bundle: .module)
        }
        return String(localized: "\(summary.remaining) cards", bundle: .module)
    }

    /// The Study action as VoiceOver reads it.
    static func spokenStudy(_ summary: TodaySummary) -> String {
        if let minutes = summary.minutes {
            return String(localized: "Study, \(summary.remaining) cards, about \(minutes) minutes", bundle: .module)
        }
        return String(localized: "Study, \(summary.remaining) cards", bundle: .module)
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
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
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
        var lines: [Line] = []
        var line = Line()
        for index in subviews.indices {
            let size = fitted(subviews[index], width: width)
            let added = line.indices.isEmpty ? size.width : line.width + spacing + size.width
            if !line.indices.isEmpty, added > width {
                lines.append(line)
                line = Line()
            }
            line.width = line.indices.isEmpty ? size.width : line.width + spacing + size.width
            line.height = max(line.height, size.height)
            line.indices.append(index)
        }
        if !line.indices.isEmpty { lines.append(line) }
        return lines
    }
}
