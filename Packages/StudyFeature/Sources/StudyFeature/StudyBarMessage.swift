import HayakiAppearance
import SwiftUI

/// What briefly takes the place of the counts in the study bar: the Undo
/// chip after a rating, or a short notice. Nothing is ever drawn over the
/// card.
struct StudyBarMessage: Equatable, Identifiable {
    enum Content: Equatable {
        /// The rating just given. Tapping the chip undoes it.
        case answer(AnsweredReview, showsInterval: Bool)
        /// The card just answered is a leech.
        case leech(String)
        /// A reviewer notice, or one a card's template asked for.
        case notice(String)
    }

    let id = UUID()
    let content: Content
    /// How long the message stays once it has appeared; nil keeps it until
    /// the next answer.
    let hold: Duration?

    static let appearing = Duration.milliseconds(180)
    static let disappearing = Duration.milliseconds(220)

    static func answer(_ answer: AnsweredReview, showsInterval: Bool) -> Self {
        Self(content: .answer(answer, showsInterval: showsInterval), hold: .milliseconds(1600))
    }

    static func leech(_ text: String) -> Self {
        Self(content: .leech(text), hold: nil)
    }

    static func notice(_ text: String, hold: Duration = .milliseconds(2500)) -> Self {
        Self(content: .notice(text), hold: hold)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
    }

    var answer: AnsweredReview? {
        if case .answer(let answer, _) = content { answer } else { nil }
    }

    /// Whether the next answer, or undoing the last one, retires it.
    var concernsLastAnswer: Bool {
        switch content {
        case .answer, .leech: true
        case .notice: false
        }
    }

    /// What VoiceOver announces when the message appears.
    var announcement: String {
        switch content {
        case .answer(let answer, let showsInterval):
            let rating = answer.rating.name
            if showsInterval, !answer.spokenInterval.isEmpty {
                return String(
                    localized: "Rated \(rating). Next review in \(answer.spokenInterval). Double-tap to undo.",
                    bundle: .module,
                    comment: "VoiceOver announcement after a rating: the rating's name and when the card comes back, such as \"3 days\"."
                )
            }
            return String(
                localized: "Rated \(rating). Double-tap to undo.",
                bundle: .module,
                comment: "VoiceOver announcement after a rating, when intervals are hidden: the rating's name."
            )
        case .leech(let text), .notice(let text):
            return text
        }
    }

    func announce() {
        AccessibilityNotification.Announcement(announcement).post()
    }
}

/// The message as the study bar draws it.
struct StudyBarMessageView: View {
    let message: StudyBarMessage
    @Environment(\.hayakiTheme) private var theme

    var body: some View {
        Group {
            switch message.content {
            case .answer(let answer, let showsInterval):
                UndoFeedbackChip(answer: answer, showsInterval: showsInterval)
            case .leech(let text):
                Text(verbatim: text)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color(hayakiRGB: SemanticColor.learning.rgb(for: theme.appearance)))
                    .padding(.horizontal, 10)
                    .frame(minHeight: 22)
                    .background(SemanticColor.learning.tint(for: theme.appearance), in: .capsule)
            case .notice(let text):
                Text(verbatim: text)
                    .foregroundStyle(SemanticColor.secondaryInk)
            }
        }
        .font(.footnote)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    /// The message's entrance and exit: 180 ms in, 220 ms out, or a
    /// crossfade with Reduce Motion.
    static func transition(reduceMotion: Bool) -> AnyTransition {
        if reduceMotion {
            return .opacity.animation(.easeInOut(duration: 0.15))
        }
        return .asymmetric(
            insertion: .scale(scale: 0.9).combined(with: .opacity).animation(.snappy(duration: 0.18)),
            removal: .opacity.animation(.easeOut(duration: 0.22))
        )
    }
}

/// "↶ Good · 3d": the arrow and the interval in the secondary ink, the
/// rating's name in its colour, on the rating's opaque tint.
struct UndoFeedbackChip: View {
    let answer: AnsweredReview
    let showsInterval: Bool
    @Environment(\.hayakiTheme) private var theme

    var body: some View {
        let secondary = SemanticColor.secondaryOnTint(for: theme.appearance)
        HStack(spacing: 5) {
            Image(systemName: "arrow.uturn.backward")
                .fontWeight(.semibold)
                .foregroundStyle(secondary)
            answer.rating.title
                .fontWeight(.semibold)
                .foregroundStyle(Color(hayakiRGB: answer.rating.semanticColor.rgb(for: theme.appearance)))
            if showsInterval, !answer.interval.isEmpty {
                Text(verbatim: "·")
                    .foregroundStyle(secondary)
                Text(answer.interval)
                    .foregroundStyle(secondary)
                    .hayakiNumeric()
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(minHeight: 22)
        .background(answer.rating.semanticColor.tint(for: theme.appearance), in: .capsule)
    }
}

extension View {
    /// While the message is the Undo chip, makes this whole view (at least
    /// 44 points tall) a button that undoes the rating.
    func undoArea(for message: StudyBarMessage?, undo: @escaping (AnsweredReview) -> Void) -> some View {
        overlay {
            if let message, case .answer(let answer, let showsInterval) = message.content {
                Button {
                    undo(answer)
                } label: {
                    Color.primary.opacity(0.001)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(.rect)
                }
                .buttonStyle(UndoAreaStyle())
                .contentShape(.rect)
                .accessibilityLabel(Text("Undo \(answer.rating.name)", bundle: .module, comment: "The study bar's Undo chip, after a rating: undoes that rating."))
                .accessibilityValue(showsInterval && !answer.spokenInterval.isEmpty
                    ? Text("Next review in \(answer.spokenInterval)", bundle: .module)
                    : Text(verbatim: ""))
                .accessibilityIdentifier("undo-feedback")
            }
        }
    }
}

private struct UndoAreaStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.primary.opacity(configuration.isPressed ? 0.08 : 0.001))
            }
            .contentShape(.rect)
    }
}

extension Rating {
    /// The rating's name as a string, for announcements and labels built
    /// around it.
    var name: String {
        switch self {
        case .again: String(localized: "Again", bundle: .module, comment: "Rating: the learner did not recall the card.")
        case .hard: String(localized: "Hard", bundle: .module, comment: "Rating: recalled with serious difficulty.")
        case .good: String(localized: "Good", bundle: .module, comment: "Rating: recalled after some thought.")
        case .easy: String(localized: "Easy", bundle: .module, comment: "Rating: recalled at once.")
        }
    }
}
