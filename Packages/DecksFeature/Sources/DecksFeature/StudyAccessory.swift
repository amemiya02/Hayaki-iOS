import HayakiAppearance
import SwiftUI

/// The app's one primary action: study the cards left today, starting with
/// the current deck; Continue on the finished screen goes on to the others.
/// Its numbers are the whole collection's, and under its name is the deck it
/// starts with. Its context menu studies the current deck or opens Custom
/// Study for it.
///
/// On iPhone with iOS 26.1 and later it fills the tab bar's bottom accessory
/// on every tab (see `syncProgressAccessory(_:idleEnabled:idle:)`); on
/// iOS 26.0 and iPad it floats above the deck list instead
/// (`FloatingStudyButton`). Show it only while cards are left.
public struct StudyAccessory: View {
    private let model: DeckListModel
    private let start: (DeckPresentation) -> Void
    @State private var trigger = 0
    @Environment(\.hayakiTheme) private var theme
    #if os(iOS)
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    #endif

    /// - Parameters:
    ///   - model: The deck list, whose Today summary the action shows.
    ///   - start: Opens what the learner asked for: `.studyAll`, or the
    ///     current deck to study or to Custom Study.
    public init(model: DeckListModel, start: @escaping (DeckPresentation) -> Void) {
        self.model = model
        self.start = start
    }

    public var body: some View {
        let summary = model.summary
        Button {
            trigger += 1
            start(.studyAll)
        } label: {
            if isInline {
                inlineLabel(summary)
            } else {
                expandedLabel(summary)
            }
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .disabled(summary.remaining == 0)
        .contextMenu { shortcuts }
        .sensoryFeedback(.impact(weight: .light), trigger: trigger)
        .accessibilityLabel(Text(verbatim: TodayCopy.spokenStudy(summary, startingWith: model.deckToStudy?.name)))
        .accessibilityIdentifier("study-action")
    }

    private var isInline: Bool {
        #if os(iOS)
        placement == .inline
        #else
        false
        #endif
    }

    /// The minimized tab bar's slot: "▶ 36".
    private func inlineLabel(_ summary: TodaySummary) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "play.fill")
                .imageScale(.small)
            Text(summary.remaining, format: .number)
                .fontWeight(.semibold)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(.rect)
    }

    /// "▶ Study" over the deck it starts with, and "36 cards · 14 min" at the
    /// trailing end. When there is no room the deck goes first, then the
    /// minutes, then the count.
    private func expandedLabel(_ summary: TodaySummary) -> some View {
        let count = TodaySummary(counts: summary.counts, studied: summary.studied)
        return HStack(spacing: 12) {
            Image(systemName: "play.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.onAccent)
                .frame(width: 36, height: 36)
                .background(theme.accent, in: .circle)
            ViewThatFits {
                words(deck: model.deckToStudy?.name, detail: TodayCopy.studyDetail(summary))
                words(detail: TodayCopy.studyDetail(summary))
                words(detail: TodayCopy.studyDetail(count))
                words()
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, 16)
        .frame(maxWidth: .infinity, minHeight: 48)
        .contentShape(.capsule)
    }

    private func words(deck: String? = nil, detail: String? = nil) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text("study_action", bundle: .module, comment: "The Study action above the tab bar: studies the cards left today, starting with the current deck.")
                    .font(.body.weight(.semibold))
                    .fixedSize()
                if let deck {
                    // Shortened to the room there is, once a few letters fit.
                    Text(verbatim: deck)
                        .font(.footnote)
                        .foregroundStyle(SemanticColor.secondaryInk)
                        .frame(idealWidth: 64, maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let detail {
                Text(verbatim: detail)
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(SemanticColor.secondaryInk)
                    .fixedSize()
            }
        }
        .lineLimit(1)
    }

    @ViewBuilder
    private var shortcuts: some View {
        if let deck = model.currentDeck {
            Button {
                start(DeckPresentation(deckID: deck.id, action: .study))
            } label: {
                Label {
                    Text("Study \(deck.name)", bundle: .module, comment: "Context menu item of the Study action: studies the current deck.")
                } icon: {
                    Image(systemName: "play")
                }
            }
            if !deck.isFiltered {
                Button {
                    start(DeckPresentation(deckID: deck.id, action: .customStudy))
                } label: {
                    Label {
                        Text("Custom Study", bundle: .module)
                    } icon: {
                        Image(systemName: "book")
                    }
                }
            }
        }
    }
}

/// The Study action as a glass capsule above the deck list, where the tab
/// bar's accessory cannot hold it: on iOS 26.0, whose accessory cannot be
/// hidden, and on iPad, where the sidebar replaces the tab bar. Hidden while
/// nothing is left.
struct FloatingStudyButton: ViewModifier {
    let model: DeckListModel
    let start: (DeckPresentation) -> Void
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var accessoryUnavailable: Bool {
        #if os(iOS)
        if #available(iOS 26.1, *) {
            return sizeClass == .regular
        }
        return true
        #else
        return true
        #endif
    }

    private var isShown: Bool {
        accessoryUnavailable && model.state == .loaded && model.summary.remaining > 0
    }

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isShown {
                    StudyAccessory(model: model, start: start)
                        .frame(minHeight: 52)
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .frame(maxWidth: 520)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? .easeInOut(duration: 0.15) : .smooth, value: isShown)
    }
}
