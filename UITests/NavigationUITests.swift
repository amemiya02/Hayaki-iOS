import XCTest

@MainActor
final class NavigationUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        let package = try XCTUnwrap(
            Bundle(for: NavigationUITests.self).url(forResource: "collection", withExtension: "colpkg")
        )
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
        }
        app = XCUIApplication()
        app.launchEnvironment["HAYAKI_UI_TEST_COLLECTION_PACKAGE"] = package.path
        app.launchArguments += ["-AppleLanguages", "(en)"]
        app.launch()
    }

    func testStudySelectionSurvivesSectionSwitchesAndImportPicker() {
        let vocabulary = deckRow("Vocabulary")
        XCTAssertTrue(vocabulary.waitForExistence(timeout: 60))
        // The Today strip and the Study action replace the Today card and
        // its two buttons.
        XCTAssertTrue(app.descendants(matching: .any)["today-strip"].exists)
        let studyAction = app.buttons["study-action"]
        XCTAssertTrue(studyAction.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["study-all"].exists)
        XCTAssertFalse(app.buttons["study-selected-deck"].exists)
        vocabulary.tap()

        let showAnswer = app.buttons["show-answer"]
        XCTAssertTrue(showAnswer.waitForExistence(timeout: 20))
        app.buttons["Close"].tap()

        // The deck just studied is the current deck: its row says so.
        XCTAssertTrue(vocabulary.waitForExistence(timeout: 10))
        XCTAssertTrue(vocabulary.label.contains("current Deck"), vocabulary.label)

        select("Browse")
        XCTAssertTrue(app.navigationBars["Browse"].waitForExistence(timeout: 10))
        select("Stats")
        XCTAssertTrue(app.navigationBars["Statistics"].waitForExistence(timeout: 10))
        // Statistics cover every deck, not the one just studied.
        let scope = app.buttons["statistics-scope"]
        XCTAssertTrue(scope.waitForExistence(timeout: 10))
        XCTAssertEqual(scope.value as? String, "All Decks")
        select("More")
        XCTAssertTrue(app.navigationBars["More"].waitForExistence(timeout: 10))
        select("Decks")
        XCTAssertTrue(vocabulary.waitForExistence(timeout: 10))
        XCTAssertTrue(vocabulary.label.contains("current Deck"), vocabulary.label)

        app.navigationBars["Decks"].buttons["deck-list-options"].tap()
        let importPackage = app.buttons["Import a Package…"]
        XCTAssertTrue(importPackage.waitForExistence(timeout: 10))
        importPackage.tap()
        app.cancelFilesPicker()
        XCTAssertTrue(vocabulary.waitForExistence(timeout: 10))
        XCTAssertTrue(vocabulary.label.contains("current Deck"), vocabulary.label)
        attachScreen("Decks after returning from More and Files")

        // The Study action's context menu studies the current deck.
        XCTAssertTrue(studyAction.waitForExistence(timeout: 10))
        studyAction.press(forDuration: 1.2)
        let studyCurrent = app.buttons["Study Vocabulary"]
        XCTAssertTrue(studyCurrent.waitForExistence(timeout: 10))
        studyCurrent.tap()
        XCTAssertTrue(showAnswer.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Vocabulary"].exists)
    }

    func testStudyActionStudiesFromAnyTab() throws {
        XCTAssertTrue(deckRow("Vocabulary").waitForExistence(timeout: 60))
        let studyAction = app.buttons["study-action"]
        XCTAssertTrue(studyAction.waitForExistence(timeout: 10))
        attachScreen("Decks with the Today strip and the Study action")

        select("Browse")
        XCTAssertTrue(app.navigationBars["Browse"].waitForExistence(timeout: 10))
        // On iPhone with iOS 26.1 and later the action sits in the tab bar
        // accessory on every tab; elsewhere it floats over Decks only.
        guard studyAction.waitForExistence(timeout: 5) else {
            throw XCTSkip("The Study action floats over Decks only on this device.")
        }
        attachScreen("Browse with the Study action in the tab bar accessory")
        studyAction.tap()
        XCTAssertTrue(app.buttons["show-answer"].waitForExistence(timeout: 20))
    }

    func testDeckDisclosureShowsAndHidesChildDecks() {
        let languages = deckRow("Languages")
        XCTAssertTrue(languages.waitForExistence(timeout: 60))
        let disclosure = app.buttons["deck-disclosure-Languages"]
        XCTAssertTrue(disclosure.exists)
        XCTAssertGreaterThanOrEqual(disclosure.frame.width, 44)
        // The chevron leads the row; there is no trailing chevron.
        XCTAssertLessThan(disclosure.frame.midX, languages.frame.minX)
        let spanish = deckRow("Spanish")
        if !spanish.exists {
            disclosure.tap()
        }
        XCTAssertTrue(spanish.waitForExistence(timeout: 10))
        // UIKit's list cell promotes a single-button row to the cell's full width,
        // so check row ordering here while DeckListModelTests verifies depth and
        // visual indentation is checked in the screenshot.
        XCTAssertGreaterThan(spanish.frame.minY, languages.frame.maxY - 1)
        attachScreen("Decks with Languages expanded")
        disclosure.tap()
        XCTAssertTrue(spanish.waitForNonExistence(timeout: 10))
    }

    func testNestedDeckCanBeCreatedAndRenamedFromADeckMenu() {
        let parent = deckRow("Languages")
        XCTAssertTrue(parent.waitForExistence(timeout: 60))
        parent.press(forDuration: 1.2)
        let createInside = app.buttons["New Deck Inside"]
        XCTAssertTrue(createInside.waitForExistence(timeout: 10))
        createInside.tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Phrases")
        app.buttons["Create"].tap()

        let child = deckRow("Phrases")
        XCTAssertTrue(child.waitForExistence(timeout: 15))
        child.press(forDuration: 1.2)
        app.buttons["Rename"].tap()
        let rename = app.alerts["Rename Deck"]
        XCTAssertTrue(rename.waitForExistence(timeout: 10))
        let renamed = rename.textFields.firstMatch
        renamed.tap()
        renamed.typeText(" and idioms")
        rename.buttons["Rename"].tap()
        XCTAssertTrue(deckRow("Phrases and idioms").waitForExistence(timeout: 10))
        attachScreen("Nested deck after rename")
    }

    func testBrowseSearchAndLastResultClearTheToolbars() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else {
            throw XCTSkip("This case verifies the iPhone tab and navigation bars.")
        }
        select("Browse")
        let navigation = app.navigationBars["Browse"]
        XCTAssertTrue(navigation.waitForExistence(timeout: 10))
        let mode = app.segmentedControls["browse-mode"]
        XCTAssertTrue(mode.waitForExistence(timeout: 10))
        XCTAssertTrue(mode.isHittable)
        let results = app.descendants(matching: .any)["browse-results"]
        XCTAssertTrue(results.waitForExistence(timeout: 10))

        // Search uses the system's default placement, which may tuck the
        // field under the title until the list is pulled down.
        let search = app.searchFields.firstMatch
        if !(search.exists && search.isHittable) {
            results.swipeDown()
        }
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        XCTAssertTrue(search.isHittable)
        XCTAssertFalse(search.frame.intersects(mode.frame))

        results.swipeUp(velocity: .fast)
        results.swipeUp(velocity: .fast)
        let lastResult = results.descendants(matching: .any)["browse-last-result"].firstMatch
        XCTAssertTrue(lastResult.waitForExistence(timeout: 10))
        XCTAssertTrue(lastResult.isHittable)
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.exists)
        XCTAssertLessThanOrEqual(lastResult.frame.maxY, tabBar.frame.minY + 1)
        // A search field at the bottom of the screen must not cover the
        // last result either.
        if search.exists, search.frame.minY > results.frame.midY {
            XCTAssertLessThanOrEqual(lastResult.frame.maxY, search.frame.minY + 1)
        }
        attachScreen("Browse search and last result clear of the toolbars")
    }

    func testTabRootsFollowTheToolbarRuleAndAddNoteOpensFromToolbarsAndKeyboard() {
        XCTAssertTrue(deckRow("Vocabulary").waitForExistence(timeout: 60))
        let decksBar = app.navigationBars["Decks"]
        // The fixture has no sync account, so Decks has no sync button yet.
        XCTAssertFalse(decksBar.buttons["deck-sync"].exists)
        XCTAssertTrue(decksBar.buttons["deck-list-options"].exists)
        XCTAssertFalse(decksBar.buttons["Import a Package…"].exists)
        // Add Note is a toolbar button, not a bar above the tab bar.
        let addNoteOutsideBars = app.buttons.matching(NSPredicate(format: "label == %@", "Add Note")).allElementsBoundByIndex
            .filter { !decksBar.frame.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) && $0.isHittable }
        XCTAssertTrue(addNoteOutsideBars.isEmpty)
        decksBar.buttons["add-note"].tap()
        closeAddNote()

        select("Browse")
        let browseBar = app.navigationBars["Browse"]
        XCTAssertTrue(browseBar.waitForExistence(timeout: 10))
        XCTAssertTrue(browseBar.buttons["Browse Options"].exists)
        browseBar.buttons["add-note"].tap()
        closeAddNote()

        select("Stats")
        let statsBar = app.navigationBars["Statistics"]
        XCTAssertTrue(statsBar.waitForExistence(timeout: 10))
        XCTAssertTrue(statsBar.buttons["statistics-options"].exists)
        pressAddNoteShortcut()
        closeAddNote()

        select("More")
        XCTAssertTrue(app.navigationBars["More"].waitForExistence(timeout: 10))
        let account = app.buttons["account-card"].firstMatch
        XCTAssertTrue(account.waitForExistence(timeout: 10))
        account.tap()
        let syncRow = app.buttons["sync-settings"].firstMatch
        XCTAssertTrue(syncRow.waitForExistence(timeout: 10))
        syncRow.tap()
        let sync = app.navigationBars["Sync"]
        XCTAssertTrue(sync.waitForExistence(timeout: 10))
        // An inline title shares the back button's row.
        let title = sync.staticTexts["Sync"]
        let back = sync.buttons.firstMatch
        XCTAssertTrue(title.exists)
        XCTAssertLessThan(abs(title.frame.midY - back.frame.midY), 12)
        attachScreen("More → Sync with an inline title")
    }

    func testStatisticsScopePeriodAndChartOptions() {
        XCTAssertTrue(deckRow("Vocabulary").waitForExistence(timeout: 60))
        select("Stats")
        let scope = app.buttons["statistics-scope"]
        XCTAssertTrue(scope.waitForExistence(timeout: 20))
        XCTAssertEqual(scope.value as? String, "All Decks")
        let daysStudied = app.descendants(matching: .any)["days-studied"].firstMatch
        XCTAssertTrue(daysStudied.waitForExistence(timeout: 20))
        XCTAssertTrue(daysStudied.label.contains("of 30"), daysStudied.label)
        // The period sits between today and the charts it applies to.
        let period = app.segmentedControls["statistics-period"]
        XCTAssertTrue(period.exists)
        XCTAssertGreaterThan(period.frame.minY, daysStudied.frame.maxY)
        XCTAssertTrue(period.buttons["1 Month"].isSelected)
        XCTAssertTrue(period.buttons["Deck Life"].exists)
        attachScreen("Statistics")

        let options = app.buttons["Future Due Options"]
        for _ in 0..<3 where !options.isHittable { app.swipeUp() }
        XCTAssertTrue(options.isHittable)
        options.tap()
        XCTAssertTrue(app.buttons["Running Total"].waitForExistence(timeout: 10))
        attachScreen("Future Due options")
        app.buttons["Running Total"].tap()

        for _ in 0..<3 where !scope.isHittable { app.swipeDown() }
        scope.tap()
        app.buttons["Geography"].firstMatch.tap()
        let chosen = NSPredicate(format: "value == %@", "Geography")
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: chosen, object: scope)], timeout: 10), .completed
        )

        scope.tap()
        app.buttons["Custom Search"].tap()
        XCTAssertTrue(app.textFields["statistics-search"].firstMatch.waitForExistence(timeout: 10))
    }

    func testBrowsePreviewNavigatesAndEditsTheShownCard() {
        select("Browse")
        let browseOptions = app.buttons["Browse Options"]
        XCTAssertTrue(browseOptions.waitForExistence(timeout: 15))
        browseOptions.tap()
        let previewAction = app.buttons["Preview"]
        XCTAssertTrue(previewAction.waitForExistence(timeout: 10))
        previewAction.tap()

        let question = app.buttons["Show Answer"]
        let answer = app.buttons["Show Question"]
        XCTAssertTrue(question.waitForExistence(timeout: 10))
        XCTAssertTrue(question.isEnabled)
        app.buttons["Next Card"].tap()
        XCTAssertTrue(answer.waitForExistence(timeout: 5))

        let options = app.buttons["Preview Options"]
        options.tap()
        app.buttons["Mark Note"].tap()
        options.tap()
        XCTAssertTrue(app.buttons["Unmark Note"].exists)
        app.buttons["Edit Note"].tap()
        XCTAssertTrue(app.navigationBars["Edit Note"].waitForExistence(timeout: 10))
        app.navigationBars["Edit Note"].buttons["Close"].tap()
        XCTAssertTrue(answer.waitForExistence(timeout: 10))
        app.buttons["Previous Card"].tap()
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        attachScreen("Browse preview with the selected card")
    }

    /// Command-N. The simulator drops the first hardware key event after the
    /// app launches, so a press that opens nothing is repeated once.
    private func pressAddNoteShortcut() {
        app.typeKey("n", modifierFlags: .command)
        if !app.navigationBars["Add Note"].waitForExistence(timeout: 3) {
            app.typeKey("n", modifierFlags: .command)
        }
    }

    private func closeAddNote() {
        let editor = app.navigationBars["Add Note"]
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.buttons["Close"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 10))
    }

    private func select(_ section: String) {
        if UIDevice.current.userInterfaceIdiom == .pad {
            let entry = app.staticTexts[section].firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 10), "The iPad sidebar shows \(section)")
            entry.tap()
        } else {
            let tab = app.tabBars.buttons[section]
            XCTAssertTrue(tab.waitForExistence(timeout: 10), "The iPhone tab bar shows \(section)")
            tab.tap()
        }
    }

    private func deckRow(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    private func attachScreen(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
