import SwiftUI

// The names of the choices of deck options.

extension NewCardGatherOrder {
    var title: Text {
        switch self {
        case .deck: Text("Deck", bundle: .module)
        case .deckThenRandomNotes: Text("Deck, then random notes", bundle: .module)
        case .lowestPosition: Text("Ascending position", bundle: .module)
        case .highestPosition: Text("Descending position", bundle: .module)
        case .randomNotes: Text("Random notes", bundle: .module)
        case .randomCards: Text("Random cards", bundle: .module)
        case .UNRECOGNIZED: Text("Other", bundle: .module)
        }
    }
}

extension NewCardSortOrder {
    var title: Text {
        switch self {
        case .template: Text("Card type, then order gathered", bundle: .module)
        case .noSort: Text("Order gathered", bundle: .module)
        case .templateThenRandom: Text("Card type, then random", bundle: .module)
        case .randomNoteThenTemplate: Text("Random note, then card type", bundle: .module)
        case .randomCard: Text("Random", bundle: .module)
        case .UNRECOGNIZED: Text("Other", bundle: .module)
        }
    }
}

extension ReviewMix {
    var title: Text {
        switch self {
        case .mixWithReviews: Text("Mix with reviews", bundle: .module)
        case .afterReviews: Text("Show after reviews", bundle: .module)
        case .beforeReviews: Text("Show before reviews", bundle: .module)
        case .UNRECOGNIZED: Text("Other", bundle: .module)
        }
    }
}

extension ReviewSortOrder {
    func title(fsrs: Bool) -> LocalizedStringResource {
        switch self {
        case .day: LocalizedStringResource("Due date, then random", bundle: .module)
        case .dayThenDeck: LocalizedStringResource("Due date, then deck", bundle: .module)
        case .deckThenDay: LocalizedStringResource("Deck, then due date", bundle: .module)
        case .intervalsAscending: LocalizedStringResource("Ascending intervals", bundle: .module)
        case .intervalsDescending: LocalizedStringResource("Descending intervals", bundle: .module)
        case .easeAscending: fsrs
            ? LocalizedStringResource("Descending difficulty", bundle: .module)
            : LocalizedStringResource("Ascending ease", bundle: .module)
        case .easeDescending: fsrs
            ? LocalizedStringResource("Ascending difficulty", bundle: .module)
            : LocalizedStringResource("Descending ease", bundle: .module)
        case .retrievabilityAscending: LocalizedStringResource("Ascending retrievability", bundle: .module)
        case .retrievabilityDescending: LocalizedStringResource("Descending retrievability", bundle: .module)
        case .relativeOverdueness: LocalizedStringResource("Relative overdueness", bundle: .module)
        case .random: LocalizedStringResource("Random", bundle: .module)
        case .added: LocalizedStringResource("Order added", bundle: .module)
        case .reverseAdded: LocalizedStringResource("Reverse order added", bundle: .module)
        case .UNRECOGNIZED: LocalizedStringResource("Other", bundle: .module)
        }
    }
}

extension ReviewSortOrder {
    static func choices(fsrs: Bool) -> [Self] {
        let basic: [Self] = [.day, .dayThenDeck, .deckThenDay, .intervalsAscending, .intervalsDescending]
        let priorities: [Self] = fsrs
            ? [.easeDescending, .easeAscending, .retrievabilityAscending, .retrievabilityDescending]
            : [.easeAscending, .easeDescending]
        return basic + priorities + [.relativeOverdueness, .random, .added, .reverseAdded]
    }
}

extension NewCardInsertionOrder {
    var title: Text {
        switch self {
        case .due: Text("Sequential", bundle: .module)
        case .random: Text("Random", bundle: .module)
        case .UNRECOGNIZED: Text("Other", bundle: .module)
        }
    }
}

extension LeechAction {
    var title: Text {
        switch self {
        case .suspend: Text("Suspend card", bundle: .module)
        case .tagOnly: Text("Tag only", bundle: .module)
        case .UNRECOGNIZED: Text("Other", bundle: .module)
        }
    }
}

extension AutoAdvanceQuestionAction {
    var title: Text {
        switch self {
        case .showAnswer: Text("Show answer", bundle: .module)
        case .showReminder: Text("Show reminder", bundle: .module)
        case .UNRECOGNIZED: Text("Other", bundle: .module)
        }
    }
}

extension AutoAdvanceAnswerAction {
    var title: Text {
        switch self {
        case .buryCard: Text("Bury card", bundle: .module)
        case .answerAgain: Text("Answer Again", bundle: .module)
        case .answerHard: Text("Answer Hard", bundle: .module)
        case .answerGood: Text("Answer Good", bundle: .module)
        case .showReminder: Text("Show reminder", bundle: .module)
        case .UNRECOGNIZED: Text("Other", bundle: .module)
        }
    }
}
