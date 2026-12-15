import XCTest

@MainActor
final class WelcomeUITests: XCTestCase {
    func testCollectionWithoutDecksOffersEveryWayToStartUntilADeckIsCreated() {
        continueAfterFailure = false
        let app = XCUIApplication()
        // English labels below, whatever the simulator's language.
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["HAYAKI_UI_TEST_EMPTY_COLLECTION"] = UUID().uuidString
        app.launch()

        let sync = app.buttons["welcome-sync"]
        XCTAssertTrue(sync.waitForExistence(timeout: 30), "A fresh collection opens Welcome")
        XCTAssertEqual(sync.label, "Sync with AnkiWeb")
        XCTAssertTrue(app.staticTexts["Welcome to Hayaki"].exists)
        // It is the Decks tab, not a screen before the app.
        XCTAssertTrue(app.tabBars.buttons["Decks"].isSelected)
        XCTAssertFalse(app.buttons["study-action"].exists)
        XCTAssertFalse(app.buttons["deck-sync"].exists)
        attachScreen("Welcome")

        app.buttons["welcome-import"].tap()
        app.cancelFilesPicker()
        XCTAssertTrue(sync.waitForExistence(timeout: 10))

        app.buttons["shared-decks"].tap()
        XCTAssertTrue(app.navigationBars["Get Shared Decks"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Import Downloaded Deck"].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(sync.waitForExistence(timeout: 10))

        // Signing in to AnkiWeb, or to the learner's own server.
        let syncBar = app.navigationBars["Sync"]
        let address = app.textFields["server-address"]
        sync.tap()
        XCTAssertTrue(syncBar.waitForExistence(timeout: 10))
        XCTAssertTrue(app.secureTextFields["password"].waitForExistence(timeout: 10))
        XCTAssertFalse(address.exists)
        syncBar.buttons["Done"].tap()
        XCTAssertTrue(syncBar.waitForNonExistence(timeout: 10))

        let selfHosted = app.buttons["welcome-self-hosted"]
        reveal(selfHosted, in: app)
        selfHosted.tap()
        XCTAssertTrue(syncBar.waitForExistence(timeout: 10))
        XCTAssertTrue(address.waitForExistence(timeout: 10))
        syncBar.buttons["Done"].tap()
        XCTAssertTrue(syncBar.waitForNonExistence(timeout: 10))

        let transfer = app.buttons["welcome-transfer"]
        reveal(transfer, in: app)
        transfer.tap()
        let guide = app.navigationBars["Transfer Guide"]
        XCTAssertTrue(guide.waitForExistence(timeout: 10))
        guide.buttons.firstMatch.tap()
        XCTAssertTrue(sync.waitForExistence(timeout: 10))

        // Still no decks, so the next launch offers the same.
        app.terminate()
        app.launch()
        XCTAssertTrue(sync.waitForExistence(timeout: 30))

        let create = app.buttons["welcome-create-deck"]
        reveal(create, in: app)
        create.tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Spanish")
        app.buttons["Create"].tap()

        let deck = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Spanish")).firstMatch
        XCTAssertTrue(deck.waitForExistence(timeout: 15))
        XCTAssertFalse(sync.exists)
        XCTAssertTrue(app.navigationBars["Decks"].exists)
        attachScreen("Decks after the first deck")
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(element.waitForExistence(timeout: 10))
        for _ in 0..<3 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable)
    }

    private func attachScreen(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
