import HayakiAppearance
import SwiftUI

/// The row of each option, on the first page, on a page of its own and among
/// search results. Without a default case, no option can lose its row.
struct OptionRow: View {
    @Bindable var model: DeckOptionsModel
    let option: DeckOption
    let saveToSubdecks: () -> Void

    var body: some View {
        switch option {
        // Preset
        case .preset:
            Picker(selection: $model.selectedPresetID) {
                ForEach(model.presets) { preset in
                    Text(verbatim: preset.name).tag(preset.id)
                }
            } label: {
                title
            }
        case .managePresets:
            ManagePresetsRow(model: model, saveToSubdecks: saveToSubdecks)

        // Daily limits
        case .newCardsPerDay:
            NumberRow(value: $model.newCardsPerDay, identifier: "new-cards-per-day") { title }
                .restorePresetDefault(model, \.newPerDay)
        case .reviewsPerDay:
            NumberRow(value: $model.reviewsPerDay, identifier: "reviews-per-day") { title }
                .restorePresetDefault(model, \.reviewsPerDay)
        case .deckLimits:
            DisclosureGroup {
                LimitOverrideRow(value: $model.deckNewCardsLimit, suggested: model.newCardsPerDay, identifier: "deck-new-limit") {
                    Text(DeckOption.newCardsPerDay.title)
                }
                LimitOverrideRow(value: $model.deckReviewsLimit, suggested: model.reviewsPerDay, identifier: "deck-review-limit") {
                    Text(DeckOption.reviewsPerDay.title)
                }
            } label: {
                LabeledContent {
                    OwnLimits(limits: model.deckLimits, otherwise: Text("Same as preset", bundle: .module))
                } label: {
                    title
                }
            }
        case .todayLimits:
            DisclosureGroup {
                LimitOverrideRow(value: $model.todayNewCardsLimit, suggested: model.suggestedTodayNewCardsLimit, identifier: "today-new-limit") {
                    Text(DeckOption.newCardsPerDay.title)
                }
                LimitOverrideRow(value: $model.todayReviewsLimit, suggested: model.suggestedTodayReviewsLimit, identifier: "today-review-limit") {
                    Text(DeckOption.reviewsPerDay.title)
                }
            } label: {
                LabeledContent {
                    OwnLimits(limits: model.todayLimits, otherwise: model.deckLimits == nil
                        ? Text("Same as preset", bundle: .module)
                        : Text("Same as this deck", bundle: .module))
                } label: {
                    title
                }
            }
        case .newCardsIgnoreReviewLimit:
            Toggle(isOn: $model.newCardsIgnoreReviewLimit) { title }
                .offerOptionDefault { model.newCardsIgnoreReviewLimit = false }
        case .limitsStartFromTop:
            Toggle(isOn: $model.applyAllParentLimits) { title }
                .offerOptionDefault { model.applyAllParentLimits = false }

        // New cards
        case .learningSteps:
            StepsRow(text: $model.learningSteps, isInvalid: model.learningStepsError != nil, identifier: "learning-steps") { title }
                .offerOptionDefault { model.learningSteps = Steps.format(model.settings.defaults.config.learnSteps) }
        case .graduatingInterval:
            NumberRow(value: $model.graduatingInterval, unit: .days, identifier: "graduating-interval") { title }
                .restorePresetDefault(model, \.graduatingIntervalGood)
        case .easyInterval:
            NumberRow(value: $model.easyGraduatingInterval, unit: .days, identifier: "easy-graduating-interval") { title }
                .restorePresetDefault(model, \.graduatingIntervalEasy)
        case .insertionOrder:
            Picker(selection: $model.newCardInsertionOrder) {
                ForEach(NewCardInsertionOrder.allCases, id: \.self) { choice in
                    choice.title.tag(choice)
                }
            } label: {
                title
            }
            .restorePresetDefault(model, \.newCardInsertOrder)

        // Lapses
        case .relearningSteps:
            StepsRow(text: $model.relearningSteps, isInvalid: model.relearningStepsError != nil, identifier: "relearning-steps") { title }
                .offerOptionDefault { model.relearningSteps = Steps.format(model.settings.defaults.config.relearnSteps) }
        case .minimumInterval:
            NumberRow(value: $model.minimumLapseInterval, unit: .days, identifier: "minimum-lapse-interval") { title }
                .restorePresetDefault(model, \.minimumLapseInterval)
        case .leechThreshold:
            NumberRow(value: $model.leechThreshold, identifier: "leech-threshold") { title }
                .restorePresetDefault(model, \.leechThreshold)
        case .leechAction:
            Picker(selection: $model.leechAction) {
                ForEach(LeechAction.allCases, id: \.self) { choice in
                    choice.title.tag(choice)
                }
            } label: {
                title
            }
            .restorePresetDefault(model, \.leechAction)

        // FSRS
        case .enableFSRS:
            Toggle(isOn: $model.fsrsEnabled) { title }
                .offerOptionDefault { model.fsrsEnabled = false }
        case .desiredRetention:
            RetentionStepper(value: $model.desiredRetention) { title }
                .offerOptionDefault { model.desiredRetention = model.settings.defaults.config.desiredRetention }
        case .deckDesiredRetention:
            Toggle(isOn: Binding {
                model.deckDesiredRetention != nil
            } set: { enabled in
                model.deckDesiredRetention = enabled ? model.desiredRetention : nil
            }) {
                title
            }
            if model.deckDesiredRetention != nil {
                RetentionStepper(value: Binding {
                    model.deckDesiredRetention ?? model.desiredRetention
                } set: { model.deckDesiredRetention = $0 }) {
                    Text("This deck", bundle: .module)
                }
            }
        case .compareRetention:
            SimulatorRow(model: model, workload: true) { title }
        case .simulator:
            SimulatorRow(model: model, workload: false) { title }
        case .weights:
            WeightsRow(model: model) { title }
            if let error = model.fsrsParameterError {
                Text(verbatim: error).foregroundStyle(.red)
            }
        case .optimizationSearch:
            VStack(alignment: .leading, spacing: 4) {
                // The search fills the row, and says nothing of what it is for.
                title
                    .font(.footnote)
                    .foregroundStyle(SemanticColor.secondaryInk)
                    .accessibilityHidden(true)
                TextField(text: $model.fsrsParameterSearch, prompt: Text(verbatim: model.defaultFSRSParameterSearch)) { title }
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
            }
            .offerOptionDefault { model.fsrsParameterSearch = "" }
        case .reschedule:
            Toggle(isOn: $model.rescheduleWithFSRS) { title }
                .offerOptionDefault { model.rescheduleWithFSRS = false }
        case .healthCheck:
            Toggle(isOn: $model.fsrsHealthCheck) { title }
                .offerOptionDefault { model.fsrsHealthCheck = false }
        // The progress of an optimization stands in for the buttons that start one.
        case .optimizePreset:
            if !model.isOptimizingFSRS {
                Button {
                    Task { await model.optimizeFSRS() }
                } label: {
                    title
                }
                .disabled(!model.canOptimizeFSRS)
                if !model.hasSavedFSRSPreset {
                    Text("Save preset changes before optimizing.", bundle: .module)
                        .foregroundStyle(.secondary)
                }
            }
        case .evaluateParameters:
            if !model.isOptimizingFSRS {
                Button {
                    Task { await model.evaluateFSRS() }
                } label: {
                    title
                }
                .disabled(!model.canOptimizeFSRS)
            }
        case .optimizeAllPresets:
            if !model.isOptimizingFSRS {
                OptimizeAllRow(model: model) { title }
                if model.daysSinceLastFSRSOptimization > 30 {
                    Text("More than 30 days have passed since all presets were optimized.", bundle: .module)
                        .foregroundStyle(.secondary)
                }
            }

        // Display order
        case .newCardGatherOrder:
            Picker(selection: $model.newCardGatherOrder) {
                ForEach(NewCardGatherOrder.allCases, id: \.self) { order in
                    order.title.tag(order)
                }
            } label: {
                title
            }
            .restorePresetDefault(model, \.newCardGatherPriority)
        case .newCardSortOrder:
            Picker(selection: $model.newCardSortOrder) {
                ForEach(NewCardSortOrder.allCases, id: \.self) { order in
                    order.title.tag(order)
                }
            } label: {
                title
            }
            .restorePresetDefault(model, \.newCardSortOrder)
        case .newReviewOrder:
            Picker(selection: $model.newReviewMix) {
                ForEach(ReviewMix.allCases, id: \.self) { mix in
                    mix.title.tag(mix)
                }
            } label: {
                title
            }
            .restorePresetDefault(model, \.newMix)
        case .interdayLearningOrder:
            Picker(selection: $model.interdayLearningReviewMix) {
                ForEach(ReviewMix.allCases, id: \.self) { mix in
                    mix.title.tag(mix)
                }
            } label: {
                title
            }
            .restorePresetDefault(model, \.interdayLearningMix)
        case .reviewSortOrder:
            Picker(selection: $model.reviewSortOrder) {
                ForEach(model.reviewSortChoices, id: \.self) { order in
                    Text(order.title(fsrs: model.fsrsEnabled)).tag(order)
                }
            } label: {
                title
            }
            .restorePresetDefault(model, \.reviewOrder)

        // Burying
        case .buryNew:
            Toggle(isOn: $model.buryNewSiblings) { title }
                .restorePresetDefault(model, \.buryNew)
        case .buryReviews:
            Toggle(isOn: $model.buryReviewSiblings) { title }
                .restorePresetDefault(model, \.buryReviews)
        case .buryInterdayLearning:
            Toggle(isOn: $model.buryInterdayLearningSiblings) { title }
                .restorePresetDefault(model, \.buryInterdayLearning)

        // Audio
        case .playAudio:
            Toggle(isOn: $model.automaticallyPlayAudio) { title }
                .restorePresetDefault(model, \.disableAutoplay)
        case .skipQuestionAudio:
            Toggle(isOn: $model.skipQuestionAudioWhenReplayingAnswer) { title }
                .restorePresetDefault(model, \.skipQuestionWhenReplayingAnswer)

        // Timers
        case .maximumAnswerSeconds:
            NumberRow(value: $model.maximumAnswerSeconds, unit: .seconds, identifier: "maximum-answer-seconds") { title }
                .restorePresetDefault(model, \.capAnswerTimeToSecs)
        case .showTimer:
            Toggle(isOn: $model.showAnswerTimer) { title }
                .restorePresetDefault(model, \.showTimer)
        case .stopTimerOnAnswer:
            Toggle(isOn: $model.stopTimerOnAnswer) { title }
                .restorePresetDefault(model, \.stopTimerOnAnswer)

        // Auto advance
        case .secondsToShowQuestion:
            DecimalOptionRow(value: $model.secondsToShowQuestion, unit: .seconds) { title }
                .restorePresetDefault(model, \.secondsToShowQuestion)
        case .secondsToShowAnswer:
            DecimalOptionRow(value: $model.secondsToShowAnswer, unit: .seconds) { title }
                .restorePresetDefault(model, \.secondsToShowAnswer)
        case .waitForAudio:
            Toggle(isOn: $model.waitForAudio) { title }
                .restorePresetDefault(model, \.waitForAudio)
        case .questionAction:
            Picker(selection: $model.questionAction) {
                ForEach(AutoAdvanceQuestionAction.allCases, id: \.self) { choice in
                    choice.title.tag(choice)
                }
            } label: {
                title
            }
            .restorePresetDefault(model, \.questionAction)
        case .answerAction:
            Picker(selection: $model.answerAction) {
                ForEach(AutoAdvanceAnswerAction.allCases, id: \.self) { choice in
                    choice.title.tag(choice)
                }
            } label: {
                title
            }
            .restorePresetDefault(model, \.answerAction)

        case .easyDays:
            EasyDaysRows(values: $model.easyDaysPercentages)

        // Advanced scheduling
        case .maximumInterval:
            NumberRow(value: $model.maximumReviewInterval, unit: .days, identifier: "maximum-review-interval") { title }
                .restorePresetDefault(model, \.maximumReviewInterval)
        case .historicalRetention:
            DecimalOptionRow(value: $model.historicalRetention, unit: .percent) { title }
                .restorePresetDefault(model, \.historicalRetention)
        case .ignoreReviewsBefore:
            Toggle(isOn: Binding {
                model.ignoreFSRSHistoryBefore != nil
            } set: { enabled in
                model.ignoreFSRSHistoryBefore = enabled ? Calendar.current.startOfDay(for: .now) : nil
            }) {
                title
            }
            if model.ignoreFSRSHistoryBefore != nil {
                DatePicker(selection: Binding {
                    model.ignoreFSRSHistoryBefore ?? .now
                } set: {
                    model.ignoreFSRSHistoryBefore = $0
                }, in: ...Date.now, displayedComponents: .date) {
                    Text("Earliest review date", bundle: .module)
                }
                FSRSCutoffEstimateLabel(model: model)
            }
        case .startingEase:
            DecimalOptionRow(value: $model.initialEase, unit: .percent) { title }
                .restorePresetDefault(model, \.initialEase)
        case .easyBonus:
            DecimalOptionRow(value: $model.easyMultiplier, unit: .percent) { title }
                .restorePresetDefault(model, \.easyMultiplier)
        case .intervalModifier:
            DecimalOptionRow(value: $model.intervalMultiplier, unit: .percent) { title }
                .restorePresetDefault(model, \.intervalMultiplier)
        case .hardInterval:
            DecimalOptionRow(value: $model.hardMultiplier, unit: .percent) { title }
                .restorePresetDefault(model, \.hardMultiplier)
        case .newInterval:
            DecimalOptionRow(value: $model.lapseMultiplier, unit: .percent) { title }
                .restorePresetDefault(model, \.lapseMultiplier)

        case .customScheduling:
            DisclosureGroup {
                TextEditor(text: $model.customScheduling)
                    .font(.system(.body, design: .monospaced))
                    .codeInput()
                    .accessibilityLabel(Text("Custom scheduling code", bundle: .module))
                    .frame(minHeight: 140)
            } label: {
                title
            }
            .offerOptionDefault { model.customScheduling = "" }
        }
    }

    private var title: Text { Text(option.title) }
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
