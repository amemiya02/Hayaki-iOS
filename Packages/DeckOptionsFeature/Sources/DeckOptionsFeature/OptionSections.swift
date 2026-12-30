import HayakiAppearance
import SwiftUI

/// Shared preset limits and two levels of overrides for the deck.
struct DailyLimitsSection: View {
    @Bindable var model: DeckOptionsModel

    var body: some View {
        Section {
            NumberRow(value: $model.newCardsPerDay, identifier: "new-cards-per-day") {
                Text("New cards/day", bundle: .module)
            }
            .restorePresetDefault(model, \.newPerDay)
            NumberRow(value: $model.reviewsPerDay, identifier: "reviews-per-day") {
                Text("Maximum reviews/day", bundle: .module)
            }
            .restorePresetDefault(model, \.reviewsPerDay)
            DisclosureGroup {
                LimitOverrideRow(value: $model.deckNewCardsLimit, suggested: model.newCardsPerDay, identifier: "deck-new-limit") {
                    Text("New cards/day", bundle: .module)
                }
                LimitOverrideRow(value: $model.deckReviewsLimit, suggested: model.reviewsPerDay, identifier: "deck-review-limit") {
                    Text("Maximum reviews/day", bundle: .module)
                }
            } label: {
                LabeledContent {
                    OwnLimits(limits: model.deckLimits, otherwise: Text("Same as preset", bundle: .module))
                } label: {
                    Text("This deck", bundle: .module)
                }
            }
            DisclosureGroup {
                LimitOverrideRow(value: $model.todayNewCardsLimit, suggested: model.suggestedTodayNewCardsLimit, identifier: "today-new-limit") {
                    Text("New cards/day", bundle: .module)
                }
                LimitOverrideRow(value: $model.todayReviewsLimit, suggested: model.suggestedTodayReviewsLimit, identifier: "today-review-limit") {
                    Text("Maximum reviews/day", bundle: .module)
                }
            } label: {
                LabeledContent {
                    OwnLimits(limits: model.todayLimits, otherwise: model.deckLimits == nil
                        ? Text("Same as preset", bundle: .module)
                        : Text("Same as this deck", bundle: .module))
                } label: {
                    Text("Today only", bundle: .module)
                }
            }
            Toggle(isOn: $model.newCardsIgnoreReviewLimit) {
                Text("New cards ignore review limit", bundle: .module)
            }
            .offerOptionDefault { model.newCardsIgnoreReviewLimit = false }
            Toggle(isOn: $model.applyAllParentLimits) {
                Text("Limits start from top", bundle: .module)
            }
            .offerOptionDefault { model.applyAllParentLimits = false }
        } header: {
            Text("Daily Limits", bundle: .module)
        } footer: {
            Text("The first two values are shared by every deck using this preset. Deck and today overrides affect this deck. Both switches apply to the whole collection.", bundle: .module)
        }
    }
}

/// The limits set for this deck or for today, or where its limits come from without any.
private struct OwnLimits: View {
    let limits: String?
    let otherwise: Text

    var body: some View {
        if let limits {
            Text(verbatim: limits)
                .hayakiNumeric()
                .foregroundStyle(SemanticColor.secondaryInk)
        } else {
            otherwise.foregroundStyle(SemanticColor.tertiaryInk)
        }
    }
}

private struct LimitOverrideRow<Label: View>: View {
    @Binding var value: Int?
    let suggested: Int
    let identifier: String
    @ViewBuilder let label: Label

    var body: some View {
        Toggle(isOn: Binding {
            value != nil
        } set: { enabled in
            value = enabled ? suggested : nil
        }) {
            label
        }
        if value != nil {
            NumberRow(value: Binding {
                value ?? suggested
            } set: { value = $0 }, identifier: identifier) {
                Text("Limit", bundle: .module)
            }
        }
    }
}

/// Learning steps for new cards and relearning steps for forgotten reviews.
struct StepsSections: View {
    @Bindable var model: DeckOptionsModel

    var body: some View {
        Section {
            StepsRow(text: $model.learningSteps, isInvalid: model.learningStepsError != nil, identifier: "learning-steps") {
                Text("Learning steps", bundle: .module)
            }
            .offerOptionDefault { model.learningSteps = Steps.format(model.settings.defaults.config.learnSteps) }
            if !model.fsrsEnabled {
                NumberRow(value: $model.graduatingInterval, unit: .days, identifier: "graduating-interval") {
                    Text("Graduating interval", bundle: .module)
                }
                .restorePresetDefault(model, \.graduatingIntervalGood)
                NumberRow(value: $model.easyGraduatingInterval, unit: .days, identifier: "easy-graduating-interval") {
                    Text("Easy interval", bundle: .module)
                }
                .restorePresetDefault(model, \.graduatingIntervalEasy)
            }
            Picker(selection: $model.newCardInsertionOrder) {
                ForEach(NewCardInsertionOrder.allCases, id: \.self) { choice in
                    choice.title.tag(choice)
                }
            } label: {
                Text("Insertion order", bundle: .module)
            }
            .restorePresetDefault(model, \.newCardInsertOrder)
        } header: {
            Text("New Cards", bundle: .module)
        } footer: {
            StepsFooter(error: model.learningStepsError) {
                Text("When a new card comes back while you learn it, such as 1m 10m 1d.", bundle: .module)
            }
        }
        Section {
            StepsRow(text: $model.relearningSteps, isInvalid: model.relearningStepsError != nil, identifier: "relearning-steps") {
                Text("Relearning steps", bundle: .module)
            }
            .offerOptionDefault { model.relearningSteps = Steps.format(model.settings.defaults.config.relearnSteps) }
            if !model.fsrsEnabled {
                NumberRow(value: $model.minimumLapseInterval, unit: .days, identifier: "minimum-lapse-interval") {
                    Text("Minimum interval", bundle: .module)
                }
                .restorePresetDefault(model, \.minimumLapseInterval)
            }
            NumberRow(value: $model.leechThreshold, identifier: "leech-threshold") {
                Text("Leech threshold", bundle: .module)
            }
            .restorePresetDefault(model, \.leechThreshold)
            Picker(selection: $model.leechAction) {
                ForEach(LeechAction.allCases, id: \.self) { choice in
                    choice.title.tag(choice)
                }
            } label: {
                Text("Leech action", bundle: .module)
            }
            .restorePresetDefault(model, \.leechAction)
        } header: {
            Text("Lapses", bundle: .module)
        } footer: {
            StepsFooter(error: model.relearningStepsError) {
                Text("When a forgotten review card comes back. Leave empty to skip relearning.", bundle: .module)
            }
        }
    }
}

/// The order in which new and review cards are shown.
struct DisplayOrderSection: View {
    @Bindable var model: DeckOptionsModel

    var body: some View {
        Section {
            Picker(selection: $model.newCardGatherOrder) {
                ForEach(NewCardGatherOrder.allCases, id: \.self) { order in
                    order.title.tag(order)
                }
            } label: {
                Text("New card gather order", bundle: .module)
            }
            .restorePresetDefault(model, \.newCardGatherPriority)
            Picker(selection: $model.newCardSortOrder) {
                ForEach(NewCardSortOrder.allCases, id: \.self) { order in
                    order.title.tag(order)
                }
            } label: {
                Text("New card sort order", bundle: .module)
            }
            .restorePresetDefault(model, \.newCardSortOrder)
            Picker(selection: $model.newReviewMix) {
                ForEach(ReviewMix.allCases, id: \.self) { mix in
                    mix.title.tag(mix)
                }
            } label: {
                Text("New/review order", bundle: .module)
            }
            .restorePresetDefault(model, \.newMix)
            Picker(selection: $model.interdayLearningReviewMix) {
                ForEach(ReviewMix.allCases, id: \.self) { mix in
                    mix.title.tag(mix)
                }
            } label: {
                Text("Interday learning/review order", bundle: .module)
            }
            .restorePresetDefault(model, \.interdayLearningMix)
            Picker(selection: $model.reviewSortOrder) {
                ForEach(model.reviewSortChoices, id: \.self) { order in
                    order.title(fsrs: model.fsrsEnabled).tag(order)
                }
            } label: {
                Text("Review sort order", bundle: .module)
            }
            .restorePresetDefault(model, \.reviewOrder)
        } header: {
            Text("Display Order", bundle: .module)
        }
    }
}

/// Whether other cards of the same note wait until the next day.
struct BuryingSection: View {
    @Bindable var model: DeckOptionsModel

    var body: some View {
        Section {
            Toggle(isOn: $model.buryNewSiblings) {
                Text("Bury new siblings", bundle: .module)
            }
            .restorePresetDefault(model, \.buryNew)
            Toggle(isOn: $model.buryReviewSiblings) {
                Text("Bury review siblings", bundle: .module)
            }
            .restorePresetDefault(model, \.buryReviews)
            Toggle(isOn: $model.buryInterdayLearningSiblings) {
                Text("Bury interday learning siblings", bundle: .module)
            }
            .restorePresetDefault(model, \.buryInterdayLearning)
        } header: {
            Text("Burying", bundle: .module)
        } footer: {
            Text("When you study a card, other cards of the same note wait until the next day.", bundle: .module)
        }
    }
}

// MARK: Rows

private struct StepsFooter<Help: View>: View {
    let error: String?
    @ViewBuilder let help: Help

    var body: some View {
        if let error {
            Label {
                Text(verbatim: error)
            } icon: {
                Image(systemName: "exclamationmark.circle.fill")
            }
            .foregroundStyle(.red)
        } else {
            help
        }
    }
}

// MARK: Option names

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
    func title(fsrs: Bool) -> Text {
        switch self {
        case .day: Text("Due date, then random", bundle: .module)
        case .dayThenDeck: Text("Due date, then deck", bundle: .module)
        case .deckThenDay: Text("Deck, then due date", bundle: .module)
        case .intervalsAscending: Text("Ascending intervals", bundle: .module)
        case .intervalsDescending: Text("Descending intervals", bundle: .module)
        case .easeAscending: fsrs
            ? Text("Descending difficulty", bundle: .module)
            : Text("Ascending ease", bundle: .module)
        case .easeDescending: fsrs
            ? Text("Ascending difficulty", bundle: .module)
            : Text("Descending ease", bundle: .module)
        case .retrievabilityAscending: Text("Ascending retrievability", bundle: .module)
        case .retrievabilityDescending: Text("Descending retrievability", bundle: .module)
        case .relativeOverdueness: Text("Relative overdueness", bundle: .module)
        case .random: Text("Random", bundle: .module)
        case .added: Text("Order added", bundle: .module)
        case .reverseAdded: Text("Reverse order added", bundle: .module)
        case .UNRECOGNIZED: Text("Other", bundle: .module)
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

private extension NewCardInsertionOrder {
    var title: Text {
        switch self {
        case .due: Text("Sequential", bundle: .module)
        case .random: Text("Random", bundle: .module)
        case .UNRECOGNIZED: Text("Other", bundle: .module)
        }
    }
}

private extension LeechAction {
    var title: Text {
        switch self {
        case .suspend: Text("Suspend card", bundle: .module)
        case .tagOnly: Text("Tag only", bundle: .module)
        case .UNRECOGNIZED: Text("Other", bundle: .module)
        }
    }
}
