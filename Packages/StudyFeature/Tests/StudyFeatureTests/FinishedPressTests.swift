import AppKit
import CollectionTesting
@testable import StudyFeature
import SwiftUI
import Testing

/// The finished screen's main button comes up where the learner was rating
/// cards a moment ago, so the press meant for the last card must not press it.
@MainActor
@Suite("Presses on the finished screen", .serialized, .timeLimit(.minutes(5)))
struct FinishedPressTests {
    @Test("The button takes no press in its first 400 ms, nor in the first 400 ms after it changes")
    func pause() {
        let start = ContinuousClock.now
        var guarded = PressGuard()
        #expect(!guarded.accepts(at: start), "Not on screen yet")

        guarded.buttonChanged(at: start)
        #expect(!guarded.accepts(at: start))
        #expect(!guarded.accepts(at: start + .milliseconds(399)))
        #expect(guarded.accepts(at: start + .milliseconds(400)))

        // The next deck is found while the learner reads the summary.
        let found = start + .seconds(5)
        guarded.buttonChanged(at: found)
        #expect(!guarded.accepts(at: found + .milliseconds(399)))
        #expect(guarded.accepts(at: found + .milliseconds(400)))
    }

    @Test("Return is ignored as the screen appears and as Continue takes the place of Back to Decks, then works")
    func returnKey() async throws {
        // A run only counts when this Mac pressed within the 400 ms.
        for _ in 0..<20 {
            let screen = FinishedScreen()
            defer { screen.close() }
            screen.pressReturn()
            guard screen.sinceChange < .milliseconds(400) else { continue }
            #expect(screen.presses == [], "The screen has just appeared")

            try await screen.pressUntilTaken(.returnKey)
            #expect(screen.presses == ["back"])

            screen.find(NextStudyDeck(deck: StudyDeck(id: 2, name: "Verbs"), count: 4))
            screen.pressReturn()
            guard screen.sinceChange < .milliseconds(400) else { continue }
            #expect(screen.presses == ["back"], "Continue has just taken the place of Back to Decks")

            try await screen.pressUntilTaken(.returnKey)
            #expect(screen.presses == ["back", "Verbs"])
            return
        }
        Issue.record("This Mac was too busy to press within 400 ms")
    }

    /// A sync that ends while the screen is open can change the next deck to
    /// another one, when its cards were studied on another device.
    @Test("Return and a click open the deck the button shows, each time the next deck changes to another", arguments: Press.allCases)
    func anotherNextDeck(press: Press) async throws {
        let screen = FinishedScreen()
        defer { screen.close() }
        for (id, name) in [(2, "Verbs"), (3, "Nouns"), (4, "Adverbs")] as [(Int64, String)] {
            screen.find(NextStudyDeck(deck: StudyDeck(id: id, name: name), count: 4))
            try await screen.pressUntilTaken(press)
            #expect(screen.presses.last == name)
        }
        // Everything else was studied there.
        screen.find(nil)
        try await screen.pressUntilTaken(press)
        #expect(screen.presses == ["Verbs", "Nouns", "Adverbs", "back"])
    }

    enum Press: CaseIterable {
        case returnKey, click
    }
}

/// The finished screen in a window outside every display.
@MainActor
private final class FinishedScreen {
    @Observable
    final class Lookup {
        var nextDeck: NextStudyDeck?
        var presses: [String] = []
    }

    private struct Screen: View {
        let lookup: Lookup

        var body: some View {
            FinishedView(
                deckName: "Spanish",
                summary: SessionSummary(
                    dailyLimitReached: false, nextLearningAt: nil, hasBuried: false, nextDayStartsAt: .now.addingTimeInterval(3600),
                    isFiltered: false, reviewed: 0, ratings: RatingBreakdown(), timeSpent: .zero, studiedToday: "",
                    learningLaterToday: 0, rolloverHour: 4, buriedCount: 0, dailyLimit: nil, deckDescription: ""
                ),
                nextDeck: lookup.nextDeck, buttonScale: 1,
                onContinue: { lookup.presses.append($0.name) }, onBack: { lookup.presses.append("back") },
                onStudyNow: {}, onUnbury: {}, onRebuild: {}, onEmpty: {}, onOptions: nil, onCustomStudy: nil
            )
        }
    }

    private let window: NSWindow
    private let lookup = Lookup()
    private var changed = ContinuousClock.now

    var presses: [String] { lookup.presses }
    /// How long ago the button came up or changed, at most.
    var sinceChange: Duration { .now - changed }

    init() {
        _ = NSApplication.shared
        window = NSWindow(
            contentRect: NSRect(x: -9000, y: -9000, width: 400, height: 800), styleMask: .borderless, backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Screen(lookup: lookup))
        window.contentView?.layoutSubtreeIfNeeded()
        window.orderBack(nil)
    }

    /// The next deck is found, and the button shows it at once.
    func find(_ deck: NextStudyDeck?) {
        changed = .now
        lookup.nextDeck = deck
        window.contentView?.layoutSubtreeIfNeeded()
    }

    /// Presses until the button takes one. Its 400 ms begin when SwiftUI shows
    /// it, which a busy Mac can put off for as long as it likes.
    func pressUntilTaken(_ press: FinishedPressTests.Press) async throws {
        let taken = presses.count
        try await eventually("the button takes a press") {
            if presses.count == taken { self.press(press) }
            return presses.count > taken
        }
    }

    func press(_ press: FinishedPressTests.Press) {
        switch press {
        case .returnKey: pressReturn()
        case .click: click()
        }
    }

    /// Clicks the middle of the button, which is 56 points tall and 8 points
    /// above the bottom edge.
    private func click() {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(
                with: type, location: NSPoint(x: 200, y: 36), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1
            ) else { return }
            window.sendEvent(event)
        }
    }

    func pressReturn() {
        guard let key = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36
        ) else { return }
        _ = window.performKeyEquivalent(with: key)
    }

    func close() {
        window.contentView = nil
        window.close()
    }
}
