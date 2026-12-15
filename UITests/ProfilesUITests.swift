import XCTest

@MainActor
final class ProfilesUITests: XCTestCase {
    func testAddSwitchAndReopenProfile() {
        continueAfterFailure = false
        let app = XCUIApplication()
        // English labels below, whatever the simulator's language.
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["HAYAKI_UI_TEST_EMPTY_COLLECTION"] = UUID().uuidString
        app.launch()

        waitForWelcome(app)
        openProfiles(app)

        let addProfile = app.buttons["add-profile"]
        XCTAssertTrue(addProfile.waitForExistence(timeout: 10))
        addProfile.tap()
        let nameField = app.textFields["profile-name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 10))
        nameField.tap()
        nameField.typeText("French")
        app.buttons["Save"].tap()

        let french = app.buttons["French"]
        XCTAssertTrue(french.waitForExistence(timeout: 10))
        french.tap()
        let confirm = app.alerts["Switch Profile?"].buttons["Switch Profile"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        // The new profile has no decks yet, so it opens its own welcome.
        app.tabBars.buttons["Decks"].tap()
        waitForWelcome(app)

        app.terminate()
        app.launch()
        openProfiles(app)
        XCTAssertTrue(french.waitForExistence(timeout: 10))
        XCTAssertTrue(french.isSelected)
    }

    private func waitForWelcome(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["welcome-sync"].waitForExistence(timeout: 30))
    }

    private func openProfiles(_ app: XCUIApplication) {
        let tab = app.tabBars.buttons["More"]
        XCTAssertTrue(tab.waitForExistence(timeout: 30))
        tab.tap()
        let account = app.buttons["account-card"].firstMatch
        XCTAssertTrue(account.waitForExistence(timeout: 10))
        // No Sync button until there is an account.
        XCTAssertFalse(app.buttons["account-sync"].exists)
        account.tap()
        let settings = app.descendants(matching: .any)["profiles-settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        XCTAssertTrue(app.navigationBars["Profiles"].waitForExistence(timeout: 10))
    }
}
