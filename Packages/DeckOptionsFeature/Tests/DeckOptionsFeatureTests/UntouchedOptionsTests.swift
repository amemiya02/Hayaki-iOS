import AnkiProto
import AppKit
import CollectionStore
import CollectionTesting
@testable import DeckOptionsFeature
import Foundation
import SwiftUI
import Testing

/// Options that were only looked at, or set back to what they were, are not changes to save.
@MainActor
@Suite("Deck options: looking is not editing", .timeLimit(.minutes(1)))
struct UntouchedOptionsTests {
    @Test("Easy Days cycled back to Normal is the preset as it was saved")
    func easyDaysBackToNormal() async throws {
        try await withTemporaryCollection { store in
            // A preset from before Anki had easy days holds no percentages.
            let deck = try await store.addDeck(named: "Spanish", preset: { $0.easyDaysPercentages = [] })
            let model = await openOptions(store, deck: deck)
            #expect(model.easyDaysPercentages.isEmpty)

            for saturday: Float in [0.5, 0, 1] {
                model.easyDaysPercentages = [1, 1, 1, 1, 1, saturday, 1]
                #expect(model.hasChanges == (saturday != 1))
            }
        }
    }

    @Test("A saved search with a name in curly quotes stays as it is, also typed back after a change")
    func searchWithCurlyName() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Spanish", preset: { $0.paramSearch = "deck:“Cool” is:review" })
            let model = await openOptions(store, deck: deck)
            let shown = model.fsrsParameterSearch
            #expect(shown == #""deck:“Cool”" is:review"#)

            for text in [shown, shown + " tag:verbs", shown] {
                model.fsrsParameterSearch = text
                #expect(model.hasChanges == (text != shown))
            }
        }
    }

    @Test("Showing a number larger than its field accepts does not change it")
    func largeNumbersFromDesktop() async throws {
        try await withTemporaryCollection { store in
            // Anki stores up to 36,500 days and 9,999 seconds.
            let deck = try await store.addDeck(named: "Spanish", preset: {
                $0.graduatingIntervalGood = 20_000
                $0.graduatingIntervalEasy = 30_000
                $0.minimumLapseInterval = 12_000
                $0.capAnswerTimeToSecs = 9_000
            })
            let model = await openOptions(store, deck: deck)
            let screen = HostedScreen(Form {
                ForEach([OptionSection.newCards, .lapses, .timers], id: \.self) { section in
                    OptionSectionView(model: model, section: section, options: section.options) {}
                }
            })
            defer { screen.close() }

            try await eventually("the numbers as they are stored") {
                screen.fields.isSuperset(of: ["20000", "30000", "12000", "9000"])
            }
            #expect(!model.hasChanges)
        }
    }
}

private extension CollectionStore {
    /// Adds a deck with a preset of its own, written straight through the core.
    func addDeck(named name: String, preset change: @Sendable (inout Anki_DeckConfig_DeckConfig.Config) -> Void) async throws -> Int64 {
        let deck = try await addDeck(named: name)
        var preset = try await core.getDeckConfigsForUpdate(.with { $0.did = deck }).defaults
        preset.id = 0
        preset.name = name
        change(&preset.config)
        try await modify(.updateDeckConfigs(.with {
            $0.targetDeckID = deck
            $0.configs = [preset]
        }))
        return deck
    }
}

/// A screen in a window that is never put on the display.
@MainActor
final class HostedScreen {
    private let window: NSWindow

    init(_ screen: some View, width: CGFloat = 400) {
        _ = NSApplication.shared
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: 1200), styleMask: .borderless, backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: screen)
        window.contentView?.layoutSubtreeIfNeeded()
    }

    /// What the text fields on the screen hold.
    var fields: Set<String> {
        func texts(in view: NSView) -> [String] {
            ((view as? NSTextField).map { [$0.stringValue] } ?? []) + view.subviews.flatMap(texts)
        }
        return Set(window.contentView.map(texts) ?? [])
    }

    var contentHeight: CGFloat { window.contentView?.fittingSize.height ?? 0 }

    func close() {
        window.contentView = nil
    }
}
