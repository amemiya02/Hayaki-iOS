import HayakiAppearance
import SwiftUI

/// Show Answer, or once the answer shows, the ratings with the interval each
/// would give. Both sit in the same spot over the bottom of the card, in an
/// area as tall on both sides, so the card never moves and the learner's
/// thumb stays in one place.
struct AnswerBar: View {
    let card: StudyCard
    let showingAnswer: Bool
    let isAnswering: Bool
    /// Whether the shown side has finished drawing. Until the question has,
    /// Show Answer reads "Loading" and cannot be pressed, so the learner
    /// never reveals a card whose question they did not see.
    let isRendered: Bool
    let minimumPress: Double
    let cooldown: Duration
    /// The learner's answer button size, 1 at 100%.
    let scale: Double
    let hideHardAndEasy: Bool
    let showsIntervals: Bool
    let onShowAnswer: () -> Void
    let onShortPress: () -> Void
    let onRate: (Rating) -> Void
    @State private var lastPress: ContinuousClock.Instant?
    @State private var rated: RatedPress?
    @State private var revealTrigger = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // The ratings are always laid out, so the area keeps their height on
        // the question side too, where they are invisible and out of reach.
        ZStack(alignment: .bottom) {
            ratings
                .opacity(showingAnswer ? 1 : 0)
                .allowsHitTesting(showingAnswer)
                .accessibilityHidden(!showingAnswer)
                .disabled(!showingAnswer || isAnswering)
            if !showingAnswer {
                showAnswerButton
                    .transition(.opacity)
            }
        }
        // Turning the card over takes 120 ms; with Reduce Motion it is a
        // plain 150 ms crossfade.
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .snappy(duration: 0.12), value: showingAnswer)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.7), trigger: revealTrigger)
        .sensoryFeedback(trigger: rated) { _, press in press?.rating.feedback }
    }

    private var ratings: some View {
        RatingButtons(hideHardAndEasy: hideHardAndEasy, scale: scale, intervals: showsIntervals ? card.intervals : nil) { rating in
            guarded {
                rated = RatedPress(rating: rating)
                onRate(rating)
            }
        }
    }

    /// Full width, in the accent, its label centred.
    private var showAnswerButton: some View {
        ReviewerPressButton(
            minimumPress: minimumPress,
            action: {
                guarded {
                    revealTrigger += 1
                    onShowAnswer()
                }
            },
            onShortPress: onShortPress
        ) {
            Group {
                if isRendered {
                    Text("Show Answer", bundle: .module)
                } else {
                    Text("Loading", bundle: .module, comment: "Show Answer while the card's question is still being drawn; it cannot be pressed yet.")
                }
            }
            .mainButtonLabel(scale: scale)
        }
        .buttonStyle(AccentFillButtonStyle())
        .hayakiProminentLabel()
        .disabled(isAnswering || !isRendered)
        .accessibilityIdentifier("show-answer")
    }

    private func guarded(_ action: () -> Void) {
        let now = ContinuousClock.now
        guard lastPress.map({ now - $0 >= cooldown }) != false else { return }
        lastPress = now
        action()
    }
}

/// The four ratings, or Again and Good alone: in one row, or at the largest
/// text sizes in two rows of two.
struct RatingButtons: View {
    let hideHardAndEasy: Bool
    /// The learner's answer button size, 1 at 100%.
    let scale: Double
    /// The interval shown on each button, or nil for none.
    let intervals: RatingIntervals?
    let onRate: (Rating) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let shown = hideHardAndEasy ? [Rating.again, .good] : Rating.allCases
        // Two by two at AX3 and larger.
        if dynamicTypeSize >= .accessibility3 {
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(Array(stride(from: 0, to: shown.count, by: 2)), id: \.self) { start in
                    GridRow {
                        ForEach(shown[start..<min(start + 2, shown.count)], id: \.self, content: button)
                    }
                }
            }
        } else {
            HStack(spacing: 8) {
                ForEach(shown, id: \.self, content: button)
            }
        }
    }

    private func button(_ rating: Rating) -> some View {
        // 64 points tall at 100%.
        RatingButton(rating: rating, interval: intervals?[rating], height: 64 * scale) { onRate(rating) }
    }
}

extension View {
    /// The label of the study screen's main button, Show Answer and then the
    /// finished screen's: as wide as its place and 56 points tall at the
    /// answer button size of 100%.
    func mainButtonLabel(scale: Double) -> some View {
        font(.body.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 56 * scale)
    }

    /// The place of the answer bar at the bottom of the study screen, and of
    /// the finished screen's main button after it.
    func answerBarPlacement() -> some View {
        frame(maxWidth: 640)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)
    }
}

/// A full-width button filled with the theme's accent, its label in the
/// theme's `onAccent`: Show Answer and the finished screen's main button.
/// Opaque, so it reads the same over any card.
struct AccentFillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        AccentFill(configuration: configuration)
    }

    private struct AccentFill: View {
        let configuration: Configuration
        @Environment(\.hayakiTheme) private var theme
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .foregroundStyle(theme.onAccent)
                .background(theme.accent, in: .capsule)
                .contentShape(.capsule)
                .opacity(isEnabled ? 1 : 0.45)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.snappy(duration: 0.12), value: configuration.isPressed)
        }
    }
}

/// One press of a rating, so pressing the same rating on the next card
/// still gives feedback.
private struct RatedPress: Equatable {
    let id = UUID()
    let rating: Rating
}

extension Rating {
    /// The tap felt on rating: firmer for Again, lighter for Good and Easy.
    var feedback: SensoryFeedback {
        switch self {
        case .again: .impact(weight: .heavy)
        case .hard: .impact(weight: .medium)
        case .good, .easy: .impact(weight: .light)
        }
    }
}

/// A rating: the interval it gives over its name, the name in the rating's
/// colour, on the rating's opaque tint rather than glass, so both stay
/// readable over any card. Good, the most used, is outlined.
private struct RatingButton: View {
    let rating: Rating
    let interval: String?
    let height: Double
    let action: () -> Void
    @Environment(\.hayakiTheme) private var theme

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                if let interval {
                    Text(interval)
                        .font(.caption)
                        .foregroundStyle(SemanticColor.secondaryOnTint(for: theme.appearance))
                        .hayakiNumeric()
                }
                rating.title
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color(hayakiRGB: rating.semanticColor.rgb(for: theme.appearance)))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: height)
        }
        .buttonStyle(RatingButtonStyle(
            tint: rating.semanticColor.tint(for: theme.appearance),
            outline: rating == .good ? Color(hayakiRGB: rating.semanticColor.rgb(for: theme.appearance)) : nil
        ))
        .accessibilityLabel(rating.title)
        .accessibilityValue(Text(interval ?? ""))
        .accessibilityIdentifier("rating-\(rating)")
    }
}

private struct RatingButtonStyle: ButtonStyle {
    let tint: Color
    let outline: Color?

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        configuration.label
            .background(tint, in: shape)
            .overlay {
                if let outline {
                    shape.strokeBorder(outline, lineWidth: 1.5)
                }
            }
            .contentShape(shape)
            // Shrinks rather than fades, so the card never shows through.
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.snappy(duration: 0.12), value: configuration.isPressed)
    }
}

private struct ReviewerPressButton<Label: View>: View {
    let minimumPress: Double
    let action: () -> Void
    let onShortPress: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var held = false

    var body: some View {
        if minimumPress == 0 {
            Button(action: action, label: label)
        } else {
            Button {
                if held { held = false } else { onShortPress() }
            } label: {
                label()
            }
            .simultaneousGesture(LongPressGesture(minimumDuration: minimumPress).onEnded { _ in
                held = true
                action()
            })
                .accessibilityAction { action() }
        }
    }
}
