import Foundation

/// The sections of deck options, in the order of the screen and of search results.
enum OptionSection: CaseIterable {
    case preset, dailyLimits, newCards, lapses
    case fsrs, desiredRetention, fsrsSimulations, fsrsParameters
    case displayOrder, burying, audio, timers, autoAdvance, easyDays, advancedScheduling, customScheduling

    /// The sections that people change most. The others are pages behind it.
    static let firstPage: [OptionSection] = [.preset, .dailyLimits, .newCards, .lapses, .fsrs, .desiredRetention, .fsrsSimulations]

    var options: [DeckOption] {
        switch self {
        case .preset: [.preset, .managePresets]
        case .dailyLimits: [.newCardsPerDay, .reviewsPerDay, .deckLimits, .todayLimits, .newCardsIgnoreReviewLimit, .limitsStartFromTop]
        case .newCards: [.learningSteps, .graduatingInterval, .easyInterval, .insertionOrder]
        case .lapses: [.relearningSteps, .minimumInterval, .leechThreshold, .leechAction]
        case .fsrs: [.enableFSRS]
        case .desiredRetention: [.desiredRetention, .deckDesiredRetention]
        case .fsrsSimulations: [.compareRetention, .simulator]
        case .fsrsParameters:
            [.weights, .optimizationSearch, .reschedule, .healthCheck, .optimizePreset, .evaluateParameters, .optimizeAllPresets]
        case .displayOrder: [.newCardGatherOrder, .newCardSortOrder, .newReviewOrder, .interdayLearningOrder, .reviewSortOrder]
        case .burying: [.buryNew, .buryReviews, .buryInterdayLearning]
        case .audio: [.playAudio, .skipQuestionAudio]
        case .timers: [.maximumAnswerSeconds, .showTimer, .stopTimerOnAnswer]
        case .autoAdvance: [.secondsToShowQuestion, .secondsToShowAnswer, .waitForAudio, .questionAction, .answerAction]
        case .easyDays: [.easyDays]
        case .advancedScheduling:
            [.maximumInterval, .historicalRetention, .ignoreReviewsBefore,
             .startingEase, .easyBonus, .intervalModifier, .hardInterval, .newInterval]
        case .customScheduling: [.customScheduling]
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .preset: LocalizedStringResource("Preset", bundle: .module)
        case .dailyLimits: LocalizedStringResource("Daily Limits", bundle: .module)
        case .newCards: LocalizedStringResource("New Cards", bundle: .module)
        case .lapses: LocalizedStringResource("Lapses", bundle: .module)
        case .fsrs: LocalizedStringResource("FSRS", bundle: .module)
        case .desiredRetention: LocalizedStringResource("Desired Retention", bundle: .module)
        case .fsrsSimulations: LocalizedStringResource("FSRS Simulations", bundle: .module)
        case .fsrsParameters: LocalizedStringResource("FSRS Parameters", bundle: .module)
        case .displayOrder: LocalizedStringResource("Display Order", bundle: .module)
        case .burying: LocalizedStringResource("Burying", bundle: .module)
        case .audio: LocalizedStringResource("Audio", bundle: .module)
        case .timers: LocalizedStringResource("Timers", bundle: .module)
        case .autoAdvance: LocalizedStringResource("Auto Advance", bundle: .module)
        case .easyDays: LocalizedStringResource("Easy Days", bundle: .module)
        case .advancedScheduling: LocalizedStringResource("Advanced Scheduling", bundle: .module)
        case .customScheduling: LocalizedStringResource("Custom Scheduling", bundle: .module)
        }
    }
}

/// The options that are changed rarely: each page is one row of the first
/// page, with a summary of what it holds.
enum OptionPage: CaseIterable {
    case fsrsParameters, displayOrder, burying, audio, timers, autoAdvance, easyDays, advanced

    var sections: [OptionSection] {
        switch self {
        case .fsrsParameters: [.fsrsParameters]
        case .displayOrder: [.displayOrder]
        case .burying: [.burying]
        case .audio: [.audio]
        case .timers: [.timers]
        case .autoAdvance: [.autoAdvance]
        case .easyDays: [.easyDays]
        case .advanced: [.advancedScheduling, .customScheduling]
        }
    }

    var title: LocalizedStringResource {
        sections.count == 1 ? sections[0].title : LocalizedStringResource("Advanced", bundle: .module)
    }
}

/// A row of the deck options, with the names a search finds it by.
enum DeckOption: CaseIterable {
    case preset, managePresets
    case newCardsPerDay, reviewsPerDay, deckLimits, todayLimits, newCardsIgnoreReviewLimit, limitsStartFromTop
    case learningSteps, graduatingInterval, easyInterval, insertionOrder
    case relearningSteps, minimumInterval, leechThreshold, leechAction
    case enableFSRS, desiredRetention, deckDesiredRetention, compareRetention, simulator
    case weights, optimizationSearch, reschedule, healthCheck, optimizePreset, evaluateParameters, optimizeAllPresets
    case newCardGatherOrder, newCardSortOrder, newReviewOrder, interdayLearningOrder, reviewSortOrder
    case buryNew, buryReviews, buryInterdayLearning
    case playAudio, skipQuestionAudio
    case maximumAnswerSeconds, showTimer, stopTimerOnAnswer
    case secondsToShowQuestion, secondsToShowAnswer, waitForAudio, questionAction, answerAction
    case easyDays
    case maximumInterval, historicalRetention, ignoreReviewsBefore
    case startingEase, easyBonus, intervalModifier, hardInterval, newInterval
    case customScheduling

    var title: LocalizedStringResource {
        switch self {
        case .preset: LocalizedStringResource("Preset", bundle: .module)
        case .managePresets: LocalizedStringResource("Manage Presets", bundle: .module)
        case .newCardsPerDay: LocalizedStringResource("New cards/day", bundle: .module)
        case .reviewsPerDay: LocalizedStringResource("Maximum reviews/day", bundle: .module)
        case .deckLimits: LocalizedStringResource("This deck", bundle: .module)
        case .todayLimits: LocalizedStringResource("Today only", bundle: .module)
        case .newCardsIgnoreReviewLimit: LocalizedStringResource("New cards ignore review limit", bundle: .module)
        case .limitsStartFromTop: LocalizedStringResource("Limits start from top", bundle: .module)
        case .learningSteps: LocalizedStringResource("Learning steps", bundle: .module)
        case .graduatingInterval: LocalizedStringResource("Graduating interval", bundle: .module)
        case .easyInterval: LocalizedStringResource("Easy interval", bundle: .module)
        case .insertionOrder: LocalizedStringResource("Insertion order", bundle: .module)
        case .relearningSteps: LocalizedStringResource("Relearning steps", bundle: .module)
        case .minimumInterval: LocalizedStringResource("Minimum interval", bundle: .module)
        case .leechThreshold: LocalizedStringResource("Leech threshold", bundle: .module)
        case .leechAction: LocalizedStringResource("Leech action", bundle: .module)
        case .enableFSRS: LocalizedStringResource("Enable FSRS", bundle: .module)
        case .desiredRetention: LocalizedStringResource("Shared preset", bundle: .module)
        case .deckDesiredRetention: LocalizedStringResource("Override for this deck", bundle: .module)
        case .compareRetention: LocalizedStringResource("Compare Desired Retention", bundle: .module)
        case .simulator: LocalizedStringResource("FSRS Simulator", bundle: .module)
        case .weights: LocalizedStringResource("Edit Weights", bundle: .module)
        case .optimizationSearch: LocalizedStringResource("Search for optimization", bundle: .module)
        case .reschedule: LocalizedStringResource("Reschedule cards on change", bundle: .module)
        case .healthCheck: LocalizedStringResource("Check parameter fit during optimization", bundle: .module)
        case .optimizePreset: LocalizedStringResource("Optimize Current Preset", bundle: .module)
        case .evaluateParameters: LocalizedStringResource("Evaluate Parameters", bundle: .module)
        case .optimizeAllPresets: LocalizedStringResource("Save and Optimize All Presets", bundle: .module)
        case .newCardGatherOrder: LocalizedStringResource("New card gather order", bundle: .module)
        case .newCardSortOrder: LocalizedStringResource("New card sort order", bundle: .module)
        case .newReviewOrder: LocalizedStringResource("New/review order", bundle: .module)
        case .interdayLearningOrder: LocalizedStringResource("Interday learning/review order", bundle: .module)
        case .reviewSortOrder: LocalizedStringResource("Review sort order", bundle: .module)
        case .buryNew: LocalizedStringResource("Bury new siblings", bundle: .module)
        case .buryReviews: LocalizedStringResource("Bury review siblings", bundle: .module)
        case .buryInterdayLearning: LocalizedStringResource("Bury interday learning siblings", bundle: .module)
        case .playAudio: LocalizedStringResource("Play audio automatically", bundle: .module)
        case .skipQuestionAudio: LocalizedStringResource("Skip question audio when replaying answer", bundle: .module)
        case .maximumAnswerSeconds: LocalizedStringResource("Maximum answer seconds", bundle: .module)
        case .showTimer: LocalizedStringResource("Show on-screen timer", bundle: .module)
        case .stopTimerOnAnswer: LocalizedStringResource("Stop timer when showing answer", bundle: .module)
        case .secondsToShowQuestion: LocalizedStringResource("Seconds to show question", bundle: .module)
        case .secondsToShowAnswer: LocalizedStringResource("Seconds to show answer", bundle: .module)
        case .waitForAudio: LocalizedStringResource("Wait for audio", bundle: .module)
        case .questionAction: LocalizedStringResource("Question action", bundle: .module)
        case .answerAction: LocalizedStringResource("Answer action", bundle: .module)
        case .easyDays: LocalizedStringResource("Easy Days", bundle: .module)
        case .maximumInterval: LocalizedStringResource("Maximum interval", bundle: .module)
        case .historicalRetention: LocalizedStringResource("Historical retention", bundle: .module)
        case .ignoreReviewsBefore: LocalizedStringResource("Ignore reviews before a date", bundle: .module)
        case .startingEase: LocalizedStringResource("Starting ease", bundle: .module)
        case .easyBonus: LocalizedStringResource("Easy bonus", bundle: .module)
        case .intervalModifier: LocalizedStringResource("Interval modifier", bundle: .module)
        case .hardInterval: LocalizedStringResource("Hard interval", bundle: .module)
        case .newInterval: LocalizedStringResource("New interval", bundle: .module)
        case .customScheduling: LocalizedStringResource("Custom Scheduling", bundle: .module)
        }
    }

    /// The titles of the rows and commands that show once this row is opened.
    private var contents: [LocalizedStringResource] {
        switch self {
        case .managePresets:
            [LocalizedStringResource("Add Preset", bundle: .module), LocalizedStringResource("Clone Preset", bundle: .module),
             LocalizedStringResource("Rename Preset", bundle: .module), LocalizedStringResource("Delete Preset", bundle: .module),
             LocalizedStringResource("Save to All Subdecks", bundle: .module)]
        case .deckLimits, .todayLimits: [DeckOption.newCardsPerDay.title, DeckOption.reviewsPerDay.title]
        case .ignoreReviewsBefore: [LocalizedStringResource("Earliest review date", bundle: .module)]
        default: []
        }
    }

    /// The option's name in Anki's own English, where the row's is not the same.
    private var nameInAnki: String? {
        switch self {
        case .managePresets: "Remove Preset"
        case .compareRetention: "Help Me Decide"
        case .weights: "FSRS parameters"
        case .healthCheck: "Check health when optimizing"
        case .playAudio: "Don't play audio automatically"
        case .stopTimerOnAnswer: "Stop on-screen timer on answer"
        case .secondsToShowQuestion: "Seconds to show question for"
        case .secondsToShowAnswer: "Seconds to show answer for"
        case .ignoreReviewsBefore: "Ignore cards reviewed before"
        default: nil
        }
    }

    /// Whether the option is for FSRS, or for the scheduler it replaces; nil if for both.
    var needsFSRS: Bool? {
        switch self {
        case .desiredRetention, .deckDesiredRetention, .compareRetention, .simulator,
             .weights, .optimizationSearch, .reschedule, .healthCheck, .optimizePreset, .evaluateParameters, .optimizeAllPresets,
             .historicalRetention, .ignoreReviewsBefore: true
        case .graduatingInterval, .easyInterval, .minimumInterval,
             .startingEase, .easyBonus, .intervalModifier, .hardInterval, .newInterval: false
        default: nil
        }
    }

    /// Whether each word of a search is in the names of the option or of its
    /// section, in the app's language or in English.
    func matches(_ query: String, in section: OptionSection, locale: Locale) -> Bool {
        // The iPhone's keyboard types a curly apostrophe, and Anki's names have straight ones.
        func plain(_ text: String) -> String { text.replacing("’", with: "'") }
        let names = ([title, section.title] + contents).flatMap { name in
            var translated = name
            translated.locale = locale
            return [plain(String(localized: translated)), plain(name.key)]
        } + [nameInAnki].compactMap(\.self)
        return plain(query).split(whereSeparator: \.isWhitespace).allSatisfy { word in
            names.contains {
                $0.range(of: word, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale) != nil
            }
        }
    }
}

extension DeckOptionsModel {
    /// The options of a section that apply to the collection's scheduler.
    func options(in section: OptionSection) -> [DeckOption] {
        section.options.filter { option in
            (option.needsFSRS ?? fsrsEnabled) == fsrsEnabled && (option != .evaluateParameters || canEvaluateFSRS)
        }
    }

    /// The options a search finds, in their sections. One that waits for FSRS
    /// is found as the switch that turns FSRS on.
    func options(matching query: String, locale: Locale = .current) -> [(section: OptionSection, options: [DeckOption])] {
        let waitsForFSRS = !fsrsEnabled && OptionSection.allCases.contains { section in
            section.options.contains { $0.needsFSRS == true && $0.matches(query, in: section, locale: locale) }
        }
        return OptionSection.allCases.compactMap { section in
            let found = options(in: section).filter { option in
                option.matches(query, in: section, locale: locale) || option == .enableFSRS && waitsForFSRS
            }
            return found.isEmpty ? nil : (section, found)
        }
    }

    /// What the options behind a page's row are set to.
    func summary(of page: OptionPage) -> String {
        switch page {
        case .fsrsParameters:
            isOptimizingFSRS
                ? String(localized: "Optimizing…", bundle: .module)
                : fsrsParameters.isEmpty
                    ? String(localized: "Default weights", bundle: .module)
                    : String(localized: "Custom weights", bundle: .module)
        case .displayOrder:
            String(localized: reviewSortOrder.title(fsrs: fsrsEnabled))
        case .burying:
            Self.list([
                buryNewSiblings ? String(localized: "New", bundle: .module) : nil,
                buryReviewSiblings ? String(localized: "Review", bundle: .module) : nil,
                buryInterdayLearningSiblings ? String(localized: "Learning", bundle: .module) : nil,
            ].compactMap(\.self)) ?? String(localized: "Off", bundle: .module)
        case .audio:
            automaticallyPlayAudio ? String(localized: "Automatic", bundle: .module) : String(localized: "Manual", bundle: .module)
        case .timers:
            String(localized: "\(maximumAnswerSeconds.formatted()) s", bundle: .module)
        case .autoAdvance:
            Self.joined([
                secondsToShowQuestion > 0 ? String(localized: "Question \(Self.seconds(secondsToShowQuestion)) s", bundle: .module) : nil,
                secondsToShowAnswer > 0 ? String(localized: "Answer \(Self.seconds(secondsToShowAnswer)) s", bundle: .module) : nil,
            ])
        case .easyDays:
            Self.joined([
                days(.reduced).map { String(localized: "\($0) reduced", bundle: .module) },
                days(.minimum).map { String(localized: "\($0) minimum", bundle: .module) },
            ])
        case .advanced:
            String(localized: "Up to \(maximumReviewInterval) days", bundle: .module)
        }
    }

    /// The weekdays that take this many reviews, such as "Sat, Sun", or nil.
    private func days(_ choice: EasyDay) -> String? {
        Self.list(zip(easyDaysPercentages, EasyDay.shortNames).filter { EasyDay($0.0) == choice }.map(\.1))
    }

    /// Grouped, such as 9,999, unlike in the field they are typed into.
    private static func seconds(_ seconds: Float) -> String {
        seconds.formatted(.optionDecimal.grouping(.automatic))
    }

    private static func list(_ parts: [String]) -> String? {
        parts.isEmpty ? nil : parts.formatted(.list(type: .and, width: .narrow))
    }

    private static func joined(_ parts: [String?]) -> String {
        let parts = parts.compactMap(\.self)
        return parts.isEmpty ? String(localized: "Off", bundle: .module) : parts.joined(separator: " · ")
    }
}
