import HayakiAppearance
import SwiftUI

/// The end of the session, or a deck with nothing left today: a neutral
/// check and "{Deck} is done for today", when studying can go on, the
/// session in one surface, then the way on (the next deck with cards left,
/// or back to the deck list) and the actions that apply.
struct FinishedView: View {
    /// The name of the deck the session studied.
    let deckName: String
    let summary: SessionSummary
    /// The deck Continue goes on to, once found.
    let nextDeck: NextStudyDeck?
    let onContinue: (StudyDeck) -> Void
    let onBack: () -> Void
    /// Studies the learning cards that have come due.
    let onStudyNow: () -> Void
    let onUnbury: () -> Void
    let onRebuild: () -> Void
    let onEmpty: () -> Void
    let onOptions: (() -> Void)?
    let onCustomStudy: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var appeared = false

    var body: some View {
        List {
            Section {
                header
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))

            if summary.reviewed > 0 {
                Section {
                    SessionSummaryCard(summary: summary)
                }
            }

            Section {
                primaryButton
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            if !actions.isEmpty {
                Section {
                    ForEach(actions) { action in
                        ActionRow(action: action)
                    }
                }
            }

            if !summary.deckDescription.isEmpty {
                Section {
                    DisclosureGroup {
                        Text(verbatim: summary.deckDescription)
                            .font(.subheadline)
                            .foregroundStyle(SemanticColor.secondaryInk)
                            .textSelection(.enabled)
                    } label: {
                        Text("About this Deck", bundle: .module, comment: "Finished screen: the collapsed section with the deck's description.")
                    }
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #endif
        .scrollContentBackground(.hidden)
        // On iPad, the same centered readable column as the study card.
        .frame(maxWidth: horizontalSizeClass == .regular ? StudyScreen.readableCardWidth : .infinity)
        .frame(maxWidth: .infinity)
        .hayakiBackground(.grouped)
        .sensoryFeedback(.success, trigger: appeared)
        .onAppear { appeared = true }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            // A neutral check: green means Due, not done.
            Image(systemName: "checkmark")
                .font(.title2.weight(.semibold))
                .foregroundStyle(SemanticColor.secondaryInk)
                .frame(width: 56, height: 56)
                .background(.quaternary, in: .circle)
                .symbolEffect(.bounce, value: reduceMotion ? false : appeared)
                .accessibilityHidden(true)
                .padding(.bottom, 8)
            Text(verbatim: String(localized: "\(deckName) is done for today", bundle: .module, comment: "Finished screen headline: the deck studied has nothing left today."))
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("finished-title")
            WhenNextLine(whenNext: summary.whenNext, onStudyNow: onStudyNow)
            if let limit = summary.dailyLimit {
                Text(verbatim: limit.text())
                    .font(.subheadline)
                    .foregroundStyle(SemanticColor.secondaryInk)
                    .hayakiNumeric()
                    .accessibilityIdentifier("daily-limit")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Continue with {deck} · 4" once another deck with cards left today is
    /// found, until then and otherwise "Back to Decks".
    private var primaryButton: some View {
        Group {
            if let next = nextDeck {
                let name = String(localized: "Continue with \(next.deck.name)", bundle: .module, comment: "Finished screen's main button: studies the next deck with cards left today.")
                Button {
                    onContinue(next.deck)
                } label: {
                    Text(verbatim: "\(name) · \(next.count.formatted())")
                        .hayakiNumeric()
                        .primaryLabel()
                }
                .accessibilityLabel(Text(verbatim: name))
                .accessibilityValue(Text(verbatim: String(localized: "\(next.count) cards", bundle: .module, comment: "How many cards a deck has left today.")))
                .accessibilityIdentifier("finished-continue")
            } else {
                Button(action: onBack) {
                    Text("Back to Decks", bundle: .module, comment: "Finished screen's main button when no other deck has cards left: closes the study screen.")
                        .primaryLabel()
                }
                .accessibilityIdentifier("finished-back")
            }
        }
        .buttonStyle(AccentFillButtonStyle())
        .hayakiProminentLabel()
        .keyboardShortcut(.defaultAction)
    }

    /// Custom Study, Deck Options, and when they apply Unbury, Rebuild and
    /// Empty. Unbury comes first when buried cards are all that is left.
    private var actions: [FinishedAction] {
        var actions: [FinishedAction] = []
        if let onCustomStudy {
            actions.append(FinishedAction(id: "custom-study", systemImage: "wand.and.stars", opensScreen: true, action: onCustomStudy) {
                Text("Custom Study", bundle: .module)
            })
        }
        if let onOptions {
            actions.append(FinishedAction(id: "deck-options", systemImage: "slider.horizontal.3", opensScreen: true, action: onOptions) {
                Text("Deck Options", bundle: .module)
            })
        }
        if summary.hasBuried {
            let unbury = FinishedAction(
                id: "unbury", systemImage: "arrow.uturn.up", opensScreen: false, action: onUnbury,
                detail: summary.buriedCount > 0
                    ? String(localized: "\(summary.buriedCount) buried Cards", bundle: .module, comment: "Under Unbury Cards on the finished screen: how many cards are buried until tomorrow.")
                    : nil
            ) {
                Text("Unbury Cards", bundle: .module)
            }
            if summary.reason == .buried {
                actions.insert(unbury, at: 0)
            } else {
                actions.append(unbury)
            }
        }
        if summary.isFiltered {
            actions.append(FinishedAction(id: "rebuild", systemImage: "arrow.clockwise", opensScreen: false, action: onRebuild) {
                Text("Rebuild Filtered Deck", bundle: .module)
            })
            actions.append(FinishedAction(id: "empty", systemImage: "tray", opensScreen: false, action: onEmpty) {
                Text("Empty Filtered Deck", bundle: .module, comment: "Finished screen: returns the filtered deck's cards to their own decks.")
            })
        }
        return actions
    }
}

private extension View {
    /// The primary button's label: centred, full width, 56 points tall.
    func primaryLabel() -> some View {
        font(.body.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 56)
    }
}

/// When studying can go on. A learning card's time counts down, and when it
/// comes due the line offers Study Now.
private struct WhenNextLine: View {
    let whenNext: WhenNext
    let onStudyNow: () -> Void

    var body: some View {
        switch whenNext {
        case .newDay:
            line(whenNext.text())
        case .learning:
            TimelineView(.periodic(from: .now, by: 1)) { context in
                if let remaining = whenNext.remaining(at: context.date), remaining > 0 {
                    line(whenNext.text(at: context.date))
                } else {
                    Button(action: onStudyNow) {
                        Text("Study Now", bundle: .module, comment: "Finished screen: studies the learning cards that have just come due.")
                            .font(.body.weight(.semibold))
                            .padding(.horizontal, 8)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .accessibilityIdentifier("finished-study-now")
                }
            }
        }
    }

    private func line(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.body)
            .foregroundStyle(SemanticColor.secondaryInk)
            .hayakiNumeric()
            .accessibilityIdentifier("finished-when-next")
    }
}

/// A row of the finished screen's actions: a monochrome icon, the title
/// with an optional detail below it, and a chevron for those that open a
/// screen.
private struct FinishedAction: Identifiable {
    let id: String
    let systemImage: String
    let opensScreen: Bool
    let action: () -> Void
    var detail: String?
    let title: Text

    init(
        id: String, systemImage: String, opensScreen: Bool, action: @escaping () -> Void,
        detail: String? = nil, title: () -> Text
    ) {
        self.id = id
        self.systemImage = systemImage
        self.opensScreen = opensScreen
        self.action = action
        self.detail = detail
        self.title = title()
    }
}

private struct ActionRow: View {
    let action: FinishedAction

    var body: some View {
        Button(action: action.action) {
            HStack(spacing: 12) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        action.title
                            .foregroundStyle(.primary)
                        if let detail = action.detail {
                            Text(verbatim: detail)
                                .font(.footnote)
                                .foregroundStyle(SemanticColor.secondaryInk)
                                .hayakiNumeric()
                        }
                    }
                } icon: {
                    Image(systemName: action.systemImage)
                        .foregroundStyle(SemanticColor.secondaryInk)
                }
                Spacer(minLength: 0)
                if action.opensScreen {
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityIdentifier("finished-\(action.id)")
    }
}

/// The session in one surface: cards studied, the time, the share answered
/// Good or Easy, and a thin bar of the ratings' shares in their colours.
private struct SessionSummaryCard: View {
    let summary: SessionSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    figure(Text(summary.reviewed, format: .number)) {
                        Text("Studied unit for \(summary.reviewed) cards", bundle: .module, comment: "Under the number of cards studied in the session, in the form that number takes: \"card studied\", \"cards studied\". Only the words: the number is shown larger above.")
                    }
                    .accessibilityIdentifier("finished-studied")
                    figure(Text(verbatim: FinishedText.duration(summary.timeSpent))) {
                        Text("Time", bundle: .module, comment: "Under the time spent studying in the session.")
                    }
                    if let percent = summary.ratings.goodOrEasyPercent {
                        figure(Text(Double(percent) / 100, format: .percent.precision(.fractionLength(0)))) {
                            Text(verbatim: String(localized: "\(Rating.good.name) or \(Rating.easy.name)", bundle: .module, comment: "Under the share of the session's reviews answered Good or Easy: the two ratings' names."))
                        }
                    }
                }
            }
            RatingSharesBar(ratings: summary.ratings)
        }
        .padding(.vertical, 6)
    }

    private func figure(_ value: Text, @ViewBuilder label: () -> Text) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            value
                .font(.title2.weight(.semibold))
                .hayakiNumeric()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            label()
                .font(.footnote)
                .foregroundStyle(SemanticColor.secondaryInk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// One thin stacked bar of the session's Again, Hard, Good and Easy ratings,
/// with the counts below it.
private struct RatingSharesBar: View {
    let ratings: RatingBreakdown
    @Environment(\.hayakiTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geometry in
                let shares = ratings.shares
                let gaps = CGFloat(max(shares.count - 1, 0)) * 2
                HStack(spacing: 2) {
                    ForEach(shares, id: \.rating) { share in
                        Capsule()
                            .fill(color(share.rating))
                            .frame(width: max(0, (geometry.size.width - gaps) * share.share))
                    }
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)

            // Side by side when they fit, one under another at large text sizes.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { legend }
                VStack(alignment: .leading, spacing: 4) { legend }
            }
        }
    }

    private func color(_ rating: Rating) -> Color {
        Color(hayakiRGB: rating.semanticColor.rgb(for: theme.appearance))
    }

    private var legend: some View {
        ForEach(Rating.allCases, id: \.self) { rating in
            HStack(spacing: 6) {
                Circle()
                    .fill(color(rating))
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                rating.title
                Text(ratings[rating], format: .number)
                    .hayakiNumeric()
            }
            .font(.footnote)
            .foregroundStyle(SemanticColor.secondaryInk)
            .fixedSize()
            .accessibilityElement(children: .combine)
        }
    }
}
