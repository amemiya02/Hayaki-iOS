import HayakiAppearance
import SwiftUI

/// A section of the deck options with the given rows: all of them on the
/// screen, or those that a search leaves.
struct OptionSectionView: View {
    let model: DeckOptionsModel
    let section: OptionSection
    let options: [DeckOption]
    /// A page with a single section has its title in the bar.
    var showsTitle = true
    let saveToSubdecks: () -> Void

    var body: some View {
        Section {
            ForEach(options, id: \.self) { option in
                OptionRow(model: model, option: option, saveToSubdecks: saveToSubdecks)
                    .disabled(model.isOptimizingFSRS)
            }
            if section == .fsrsParameters {
                FSRSOptimizationStatus(model: model)
            }
        } header: {
            // The one row of Custom Scheduling says what it is.
            if showsTitle, section != .customScheduling {
                Text(section.title)
            }
        } footer: {
            footer
        }
    }

    @ViewBuilder
    private var footer: some View {
        switch section {
        case .preset:
            // Whether other decks use the preset too, so that changing it
            // changes them as well.
            let count = model.selectedPreset?.deckCount ?? 1
            count > 1
                ? Text("Used by \(count) decks. Changes apply to all of them.", bundle: .module)
                : Text("Used only by this deck.", bundle: .module)
        case .dailyLimits:
            Text("The first two values are shared by every deck using this preset. Deck and today overrides affect this deck. Both switches apply to the whole collection.", bundle: .module)
        case .newCards:
            OptionFooter(error: model.learningStepsError) {
                Text("When a new card comes back while you learn it, such as 1m 10m 1d.", bundle: .module)
            }
        case .lapses:
            OptionFooter(error: model.relearningStepsError) {
                Text("When a forgotten review card comes back. Leave empty to skip relearning.", bundle: .module)
            }
        case .fsrs:
            Text("FSRS estimates how well you remember each card, then uses your desired retention to schedule reviews. This setting applies to the whole collection.", bundle: .module)
        case .desiredRetention:
            let retention = model.deckDesiredRetention ?? model.desiredRetention
            if retention > 0.95 {
                Text("Above 95%, the number of reviews can increase sharply.", bundle: .module)
            } else if retention < 0.8 {
                Text("Below 80%, you may spend more time relearning forgotten cards.", bundle: .module)
            } else {
                Text("The target percentage of cards you remember when they are due.", bundle: .module)
            }
            FSRSWorkloadEstimateLabel(model: model)
        case .fsrsSimulations:
            if model.canSimulateFSRS {
                Text("Experiment with limits and retention to estimate the workload before changing the preset.", bundle: .module)
            } else {
                Text("Save the preset and weights before running a simulation.", bundle: .module)
            }
        case .fsrsParameters:
            if model.rescheduleWithFSRS {
                Text("Saving may make many cards due immediately. Rescheduling applies across the collection and adds entries to review history.", bundle: .module)
            } else {
                Text("Optimization uses your review history. Save to apply new parameters.", bundle: .module)
            }
        case .burying:
            Text("When you study a card, other cards of the same note wait until the next day.", bundle: .module)
        case .autoAdvance:
            Text("A delay of zero disables the timed action for that side.", bundle: .module)
        case .easyDays:
            Text("Space future reviews away from days with less study time.", bundle: .module)
        case .customScheduling:
            Text("Custom scheduling is a collection-wide setting.", bundle: .module)
        case .displayOrder, .audio, .timers, .advancedScheduling:
            EmptyView()
        }
    }
}

/// What a section is for, or what is wrong with a value in it.
struct OptionFooter<Help: View>: View {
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

/// The options that are changed rarely, on a page of their own.
struct OptionPageScreen: View {
    let model: DeckOptionsModel
    let page: OptionPage
    let saveToSubdecks: () -> Void

    var body: some View {
        Form {
            ForEach(page.sections, id: \.self) { section in
                OptionSectionView(
                    model: model, section: section, options: model.options(in: section),
                    showsTitle: page.sections.count > 1, saveToSubdecks: saveToSubdecks
                )
            }
        }
        .hayakiScrollBackground()
        .navigationTitle(Text(page.title))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

/// What a search finds, in the sections of the screen and just as editable.
struct OptionSearchResults: View {
    let model: DeckOptionsModel
    let query: String
    let saveToSubdecks: () -> Void

    var body: some View {
        let results = model.options(matching: query)
        Form {
            ForEach(results, id: \.section) { section, options in
                OptionSectionView(model: model, section: section, options: options, saveToSubdecks: saveToSubdecks)
            }
        }
        .hayakiScrollBackground()
        .overlay {
            if results.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
    }
}
