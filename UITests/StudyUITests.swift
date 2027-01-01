import XCTest

/// Studying in the assembled app: the deck list, the full-screen study screen
/// and the card drawn in its web view.
///
/// The app starts from a throwaway copy of the fixture collection package
/// (see `UITestLaunch` in AppShell), whose Geography deck has new Cloze
/// cards. Screens are attached to the test results for review.
@MainActor
final class StudyUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        let package = try XCTUnwrap(
            Bundle(for: StudyUITests.self).url(forResource: "collection", withExtension: "colpkg"),
            "The fixture collection package is missing from the UI test bundle"
        )
        // On an iPad, landscape: the sidebar sits beside the deck list rather
        // than over it.
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
        }
        app = XCUIApplication()
        // English labels below, whatever the simulator's language.
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["HAYAKI_UI_TEST_COLLECTION_PACKAGE"] = package.path
        app.launch()
    }

    func testOpeningADeckRevealingAndRatingACard() throws {
        openDeck("Geography")
        // Close, the deck over its counts, Undo and the study actions sit in
        // the system navigation bar, in that order.
        let navigationBar = app.navigationBars.firstMatch
        let counts = navigationBar.descendants(matching: .any)["study-counts"]
        XCTAssertTrue(counts.waitForExistence(timeout: 20))
        let countsBefore = counts.label
        // VoiceOver hears the counts with their words, the current queue and
        // the time left, whether or not the words fit on screen.
        XCTAssertTrue(countsBefore.contains(" new, "), countsBefore)
        XCTAssertTrue(countsBefore.contains(" due, current: new, about "), countsBefore)
        XCTAssertTrue(countsBefore.hasSuffix("minutes.") || countsBefore.hasSuffix("minute."), countsBefore)
        let close = navigationBar.buttons["Close"]
        XCTAssertTrue(close.exists)
        let undoButton = navigationBar.buttons["Undo"]
        XCTAssertTrue(undoButton.exists, "Undo keeps its place in the bar")
        XCTAssertFalse(undoButton.isEnabled, "Nothing to undo yet")
        let studyActions = navigationBar.buttons["Study Actions"]
        XCTAssertTrue(studyActions.exists)
        XCTAssertLessThan(close.frame.midX, counts.frame.midX)
        XCTAssertLessThan(counts.frame.midX, undoButton.frame.midX)
        XCTAssertLessThan(undoButton.frame.midX, studyActions.frame.midX)
        // iOS 26+ Liquid Glass toolbar items sit inside a 44 pt capsule with a 36 pt glyph frame.
        XCTAssertGreaterThanOrEqual(undoButton.frame.height, 36)
        // The Decks toolbar's Add Note stays in the hierarchy under the study
        // screen, so the menu's own Add Note is one more.
        let addNote = app.buttons.matching(NSPredicate(format: "label == %@", "Add Note"))
        let addNoteOutsideMenu = addNote.count
        studyActions.tap()
        let reviewerSettings = app.buttons["Reviewer Settings"]
        XCTAssertTrue(reviewerSettings.waitForExistence(timeout: 5))
        XCTAssertEqual(addNote.count, addNoteOutsideMenu + 1, "Add Note is in the study menu")
        // Dismiss the menu without choosing an action: tap beside it, since
        // the full reviewer menu reaches past the middle of the screen.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.5)).tap()
        XCTAssertTrue(reviewerSettings.waitForNonExistence(timeout: 5))
        // A Cloze card's question is drawn in the web view, with its deletion
        // hidden. Generous: the web view's first page load can take many
        // seconds on a busy machine.
        let hiddenDeletion = app.webViews.staticTexts
            .matching(NSPredicate(format: "label CONTAINS %@", "[...]")).firstMatch
        XCTAssertTrue(hiddenDeletion.waitForExistence(timeout: 60), "The question is drawn")
        // Show Answer works only once the question is on screen.
        let showAnswer = app.buttons["show-answer"]
        XCTAssertTrue(showAnswer.waitForEnabled(timeout: 20))
        XCTAssertEqual(showAnswer.label, "Show Answer")
        attachScreen("1 question")

        showAnswer.tap()
        let good = app.buttons["rating-good"]
        XCTAssertTrue(good.waitForExistence(timeout: 10))
        // The answer side fills the deletion in.
        XCTAssertTrue(hiddenDeletion.waitForNonExistence(timeout: 30), "The answer is drawn")
        XCTAssertTrue(app.webViews.staticTexts.firstMatch.exists, "The answer is drawn")
        for rating in ["again", "hard", "good", "easy"] {
            XCTAssertTrue(app.buttons["rating-\(rating)"].exists)
            XCTAssertFalse(app.buttons["rating-\(rating)"].value as? String ?? "" == "", "\(rating) shows an interval")
        }
        attachScreen("2 answer")

        good.tap()
        // The rating shows as the Undo chip, in the counts' place in the bar
        // and never over the card.
        let undo = app.buttons["undo-feedback"]
        if !undo.exists {
            XCTAssertTrue(undo.waitForExistence(timeout: 10))
        }
        XCTAssertEqual(undo.label, "Undo Good")
        XCTAssertLessThanOrEqual(undo.frame.maxY, navigationBar.frame.maxY + 1)
        XCTAssertGreaterThanOrEqual(undo.frame.height, 44)
        attachScreen("3 undo chip")
        // Then the counts come back, lower, over the next question, and
        // Undo stays in the bar.
        XCTAssertTrue(undo.waitForNonExistence(timeout: 10))
        XCTAssertTrue(counts.waitForExistence(timeout: 10))
        XCTAssertNotEqual(counts.label, countsBefore)
        XCTAssertTrue(undoButton.isEnabled, "Undo stays after the chip has gone")
        XCTAssertTrue(app.buttons["show-answer"].waitForExistence(timeout: 10))
        attachScreen("4 next question")
    }

    func testTheUndoChipUndoesTheRating() throws {
        openDeck("Geography")
        let counts = app.navigationBars.firstMatch.descendants(matching: .any)["study-counts"]
        XCTAssertTrue(counts.waitForExistence(timeout: 20))
        let countsBefore = counts.label
        let showAnswer = app.buttons["show-answer"]
        XCTAssertTrue(showAnswer.waitForEnabled(timeout: 60))
        showAnswer.tap()
        let good = app.buttons["rating-good"]
        XCTAssertTrue(good.waitForExistence(timeout: 10))
        good.tap()

        let undo = app.buttons["undo-feedback"]
        if !undo.exists {
            XCTAssertTrue(undo.waitForExistence(timeout: 10))
        }
        undo.tap()
        // The same card is back on its question, with the counts as before.
        XCTAssertTrue(undo.waitForNonExistence(timeout: 10))
        XCTAssertTrue(counts.waitForExistence(timeout: 10))
        XCTAssertEqual(counts.label, countsBefore)
        XCTAssertTrue(showAnswer.waitForEnabled(timeout: 20))
    }

    func testStudyingADeckToTheEnd() throws {
        openDeck("Geography")
        let finished = app.staticTexts["finished-title"]
        var reviews = 0
        // Easy takes each card out of today's study, so the deck runs out.
        while !finished.waitForExistence(timeout: 3) {
            XCTAssertTrue(app.buttons["show-answer"].waitForEnabled(timeout: 20))
            app.buttons["show-answer"].tap()
            XCTAssertTrue(app.buttons["rating-easy"].waitForExistence(timeout: 10))
            app.buttons["rating-easy"].tap()
            reviews += 1
            XCTAssertLessThan(reviews, 6, "The session should end")
        }
        XCTAssertGreaterThan(reviews, 0)
        XCTAssertEqual(finished.label, "Geography is done for today")
        // When studying can go on, then the session in one surface: the
        // cards studied as a figure over its words.
        XCTAssertTrue(app.staticTexts["finished-when-next"].exists)
        let studied = app.descendants(matching: .any)["finished-studied"]
        XCTAssertTrue(studied.exists)
        XCTAssertTrue(studied.label.hasPrefix("\(reviews)"), studied.label)
        XCTAssertTrue(studied.label.contains("studied"), studied.label)
        // Other decks still have cards, so the main button goes on to the
        // next of them, with its count, once that deck is found.
        let continueButton = app.buttons["finished-continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 10))
        XCTAssertTrue(continueButton.label.hasPrefix("Continue with "), continueButton.label)
        XCTAssertFalse(app.buttons["finished-back"].exists)
        XCTAssertTrue(app.buttons["finished-custom-study"].exists)
        XCTAssertTrue(app.buttons["finished-deck-options"].exists)
        // No gear in the bar: Deck Options is in the list and in the menu.
        XCTAssertFalse(app.navigationBars.firstMatch.buttons["Reviewer Settings"].exists)
        XCTAssertTrue(app.navigationBars.firstMatch.buttons["Study Actions"].exists)
        attachScreen("4 finished")

        app.navigationBars.firstMatch.buttons["Close"].tap()
        let geography = deckRow("Geography")
        XCTAssertTrue(geography.waitForExistence(timeout: 10))
        // The deck list shows the finished deck as done for today.
        XCTAssertTrue(geography.label.contains("done for today"), geography.label)
        attachScreen("5 deck list after")

        geography.tap()
        XCTAssertTrue(finished.waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["finished-studied"].exists, "Nothing studied in this session")
        attachScreen("6 nothing left")

        // Continue studies the next deck in place, on the same screen.
        let next = app.buttons["finished-continue"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        let nextDeck = try XCTUnwrap(next.label.components(separatedBy: "Continue with ").last)
        next.tapPastPressGuard()
        XCTAssertTrue(app.buttons["show-answer"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.navigationBars.firstMatch.staticTexts[nextDeck].waitForExistence(timeout: 10), nextDeck)
        XCTAssertTrue(app.navigationBars.firstMatch.descendants(matching: .any)["study-counts"].exists)
        attachScreen("7 continued")
    }

    func testEditingFromReviewerReturnsToTheSameAnswer() {
        openDeck("Geography")
        let counts = app.descendants(matching: .any)["study-counts"]
        XCTAssertTrue(counts.waitForExistence(timeout: 20))
        let countsBefore = counts.label

        XCTAssertTrue(app.buttons["show-answer"].waitForEnabled(timeout: 60))
        app.buttons["show-answer"].tap()
        let good = app.buttons["rating-good"]
        XCTAssertTrue(good.waitForExistence(timeout: 10))
        app.buttons["Study Actions"].tap()
        app.buttons["Edit Note"].tap()

        let extra = app.descendants(matching: .any)["note-field-1"].firstMatch
        XCTAssertTrue(extra.waitForExistence(timeout: 10))
        extra.tap()
        extra.typeText("UpdatedEditorAnswer")
        app.buttons["submit-note"].tap()

        XCTAssertTrue(good.waitForExistence(timeout: 10))
        let editedAnswer = app.webViews.staticTexts
            .matching(NSPredicate(format: "label CONTAINS %@", "UpdatedEditorAnswer")).firstMatch
        XCTAssertTrue(editedAnswer.waitForExistence(timeout: 30))
        XCTAssertEqual(counts.label, countsBefore)
        attachScreen("Edited card in the same study session")
    }

    func testEditingPreviewingAndDeletingFromBrowse() {
        if UIDevice.current.userInterfaceIdiom == .pad {
            app.staticTexts["Browse"].firstMatch.tap()
        } else {
            app.tabBars.buttons["Browse"].tap()
        }
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "gracias")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        card.tap()

        let edit = app.buttons["Edit Note"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        edit.tap()
        let back = app.descendants(matching: .any)["note-field-1"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        back.tap()
        back.typeText("BrowseEditorAnswer")

        let preview = app.buttons["preview-note"]
        preview.tap()
        XCTAssertTrue(app.webViews.staticTexts["gracias"].waitForExistence(timeout: 30))
        attachScreen("Draft question")
        app.buttons["flip-note-preview"].tap()
        let answer = app.webViews.staticTexts
            .matching(NSPredicate(format: "label CONTAINS %@", "BrowseEditorAnswer")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 30))
        attachScreen("Draft answer")
        app.navigationBars["Preview"].buttons.firstMatch.tap()
        app.buttons["submit-note"].tap()

        XCTAssertTrue(edit.waitForExistence(timeout: 10), "Browse keeps the same card open")
        let saved = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "BrowseEditorAnswer")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 10), "The same card's detail shows the edited note")
        edit.tap()

        app.buttons["Editor Options"].tap()
        app.buttons["Delete Note"].tap()
        let confirmation = app.alerts["Delete Note?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 10))
        confirmation.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["submit-note"].exists)
        app.buttons["Editor Options"].tap()
        app.buttons["Delete Note"].tap()
        XCTAssertTrue(confirmation.waitForExistence(timeout: 10))
        confirmation.buttons["Delete"].tap()

        XCTAssertTrue(app.navigationBars["Browse"].waitForExistence(timeout: 10))
        XCTAssertTrue(card.waitForNonExistence(timeout: 10))
    }

    private func deckRow(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    private func openDeck(_ name: String) {
        let row = deckRow(name)
        XCTAssertTrue(row.waitForExistence(timeout: 60), "The deck list shows \(name)")
        attachScreen("0 deck list")
        row.tap()
    }

    private func attachScreen(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

extension XCUIElement {
    /// Waits until the element exists and is enabled, as Show Answer is once
    /// the card's question has drawn.
    func waitForEnabled(timeout: TimeInterval) -> Bool {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND isEnabled == true"), object: self)
        return XCTWaiter().wait(for: [ready], timeout: timeout) == .completed
    }

    /// Taps the finished screen's main button, which takes no press in the
    /// first 400 ms after it comes up or changes.
    func tapPastPressGuard() {
        Thread.sleep(forTimeInterval: 0.5)
        tap()
    }
}
