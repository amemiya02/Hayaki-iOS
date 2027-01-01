import AnkiProto
import CollectionStore
import CollectionTesting
@testable import DeckOptionsFeature
import Foundation
import SwiftUI
import Testing

/// Deck options are a first page, pages behind it, and a search over both.
@MainActor
@Suite("Deck options: pages and search", .timeLimit(.minutes(1)))
struct OptionSearchTests {
    @Test("Each option has one place, on the first page or on a page behind it")
    func everyOptionHasAPlace() {
        #expect(names(OptionSection.allCases.flatMap(\.options)) == names(DeckOption.allCases))
        #expect(names(OptionSection.firstPage + OptionPage.allCases.flatMap(\.sections)) == names(OptionSection.allCases))
    }

    @Test("A search finds each option by its name in the app's language and in English", arguments: ["en", "zh-Hans", "ja"])
    func findsEveryOption(language: String) {
        let locale = Locale(identifier: language)
        for section in OptionSection.allCases {
            for option in section.options {
                var translated = option.title
                translated.locale = locale
                for name in [String(localized: translated), option.title.key] {
                    #expect(option.matches(name, in: section, locale: locale), "\(name)")
                }
            }
        }
    }

    @Test("In Chinese and Japanese, a search takes the translation, a part of it, or the English name", arguments: [
        ("zh-Hans", ["最长间隔", "最长", "maximum interval"]), ("ja", ["最大間隔", "最大", "Maximum Interval"]),
    ])
    func findsTranslations(language: String, queries: [String]) async throws {
        try await withOptions { model in
            for query in queries {
                #expect(model.found(query, Locale(identifier: language)).contains(.maximumInterval), "\(query)")
            }
        }
    }

    @Test("A search finds an option by what Anki calls it", arguments: [
        ("Timers", DeckOption.maximumAnswerSeconds),
        ("stop on-screen timer on answer", .stopTimerOnAnswer),
        ("Seconds to show question for", .secondsToShowQuestion),
        ("don't play audio automatically", .playAudio),
        // As the iPhone's keyboard types it.
        ("don’t play", .playAudio),
        ("Ignore cards reviewed before", .ignoreReviewsBefore),
        ("Check health when optimizing", .healthCheck),
        ("Optimize All Presets", .optimizeAllPresets),
        ("Help Me Decide", .compareRetention),
        ("Remove Preset", .managePresets),
        ("reviews/day", .todayLimits),
    ])
    func findsAnkisName(query: String, option: DeckOption) async throws {
        try await withOptions { model in
            model.fsrsEnabled = true
            for language in ["en", "zh-Hans", "ja"] {
                #expect(model.found(query, Locale(identifier: language)).contains(option))
            }
        }
    }

    @Test("A section's name finds all of its options, and the results keep the order of the screen")
    func findsSections() async throws {
        try await withOptions { model in
            let english = Locale(identifier: "en")
            let burying = model.options(matching: "BURYING", locale: english)
            #expect(burying.map(\.section) == [.burying])
            #expect(burying.first?.options == [.buryNew, .buryReviews, .buryInterdayLearning])
            let sections = model.options(matching: "interval", locale: english).map(\.section)
            #expect(sections == [.newCards, .lapses, .advancedScheduling])
            #expect(model.options(matching: "no such option", locale: english).isEmpty)
        }
    }

    @Test("Without FSRS, a search for one of its options finds the switch that brings it")
    func findsTheSwitchOfFSRS() async throws {
        try await withOptions { model in
            let english = Locale(identifier: "en")
            model.fsrsEnabled = false
            #expect(model.found("desired retention", english) == [.enableFSRS])
            model.fsrsEnabled = true
            #expect(model.found("desired retention", english) == [.desiredRetention, .deckDesiredRetention, .compareRetention])
        }
    }

    @Test("The row of a page says what its options are set to")
    func summaries() async throws {
        try await withOptions { model in
            #expect(model.summary(of: .timers) == "60 s")
            #expect(model.summary(of: .easyDays) == "Off")
            #expect(model.summary(of: .autoAdvance) == "Off")
            #expect(model.summary(of: .burying) == "Off")
            #expect(model.summary(of: .audio) == "Automatic")
            #expect(model.summary(of: .displayOrder) == "Due date, then random")
            model.maximumReviewInterval = 365
            #expect(model.summary(of: .advanced) == "Up to 365 days")
            #expect(model.summary(of: .fsrsParameters) == "Default weights")

            let days = EasyDay.shortNames
            model.easyDaysPercentages = [1, 1, 1, 1, 1, 0.5, 0.5]
            #expect(model.summary(of: .easyDays) == "\(list(days[5...])) reduced")
            model.easyDaysPercentages = [0, 1, 1, 1, 1, 0.5, 1]
            #expect(model.summary(of: .easyDays) == "\(days[5]) reduced · \(days[0]) minimum")
            model.secondsToShowAnswer = 2.5
            #expect(model.summary(of: .autoAdvance) == "Answer 2.5 s")
            model.secondsToShowQuestion = 10
            #expect(model.summary(of: .autoAdvance) == "Question 10 s · Answer 2.5 s")
            model.buryNewSiblings = true
            model.buryInterdayLearningSiblings = true
            #expect(model.summary(of: .burying) == list(["New", "Learning"]))
            model.automaticallyPlayAudio = false
            #expect(model.summary(of: .audio) == "Manual")
        }
    }

    @Test("The rows of Timers and Auto Advance write a large number alike")
    func summariesOfLargeNumbers() async throws {
        try await withOptions { model in
            model.maximumAnswerSeconds = 7200
            model.secondsToShowQuestion = 7200
            model.secondsToShowAnswer = 1234.5
            let number = 7200.formatted()
            #expect(number != "7200")
            #expect(model.summary(of: .timers) == "\(number) s")
            #expect(model.summary(of: .autoAdvance) == "Question \(number) s · Answer \(1234.5.formatted()) s")
        }
    }

    @Test("The row of Auto Advance shows the seconds as they were set, not as a Float holds them")
    func summaryOfDecimals() async throws {
        try await withOptions { model in
            model.secondsToShowQuestion = 33.3
            model.secondsToShowAnswer = 17.3
            #expect(model.summary(of: .autoAdvance) == "Question 33.3 s · Answer 17.3 s")

            // Each value that the field of desktop Anki steps through.
            model.secondsToShowAnswer = 0
            for tenths in 1...600 {
                model.secondsToShowQuestion = Float(tenths) / 10
                #expect(model.summary(of: .autoAdvance) == "Question \((Double(tenths) / 10).formatted()) s")
            }
        }
    }

    @Test("Opening each page and a search leaves nothing to save and the stored options as they were", arguments: [false, true])
    func openingChangesNothing(fsrs: Bool) async throws {
        try await withTemporaryCollection { store in
            let fixture = try await store.addDesktopPreset()
            if fsrs {
                let model = await openOptions(store, deck: fixture.deckID)
                model.fsrsEnabled = true
                #expect(await model.save())
            }
            let before = try await store.snapshot(fixture)
            let model = await openOptions(store, deck: fixture.deckID)

            let first = HostedScreen(DeckOptionsScreen(model: model))
            try await eventually("the first page") { first.fields.isSuperset(of: ["15", "150", "2m 20m 2h", "5m 1h"]) }
            first.close()
            for page in OptionPage.allCases {
                let screen = HostedScreen(OptionPageScreen(model: model, page: page) {})
                try await Task.sleep(for: .milliseconds(50))
                if page == .timers { #expect(screen.fields.contains("45")) }
                screen.close()
                #expect(!model.hasChanges, "\(page)")
            }
            let search = HostedScreen(OptionSearchResults(model: model, query: "seconds") {})
            try await eventually("results") { search.fields.isSuperset(of: ["45", "12", "8"]) }
            search.close()

            #expect(!model.hasChanges)
            #expect(await model.save())
            let after = try await store.snapshot(fixture)
            #expect(after.storedPreset == before.storedPreset)
            #expect(after.screenData == before.screenData)
            #expect(after.deck.normal == before.deck.normal)
        }
    }

    private func names(_ cases: [some Any]) -> [String] { cases.map { "\($0)" }.sorted() }

    /// The names as the learner's region lists them.
    private func list(_ names: some Collection<String>) -> String { Array(names).formatted(.list(type: .and, width: .narrow)) }

    private func withOptions(_ body: (DeckOptionsModel) async throws -> Void) async throws {
        try await withTemporaryCollection { store in
            try await body(await openOptions(store, deck: try await store.addDeck(named: "Spanish")))
        }
    }
}

private extension DeckOptionsModel {
    func found(_ query: String, _ locale: Locale) -> [DeckOption] {
        options(matching: query, locale: locale).flatMap(\.options)
    }
}
