import XCTest

/// How long the learner waits for a deck's first card, and how often the page
/// that draws the cards loads for it. The times come from the `First Card`
/// signpost (see `FirstCardSignpost` in StudyFeature).
@MainActor
final class StudyPerformanceUITests: XCTestCase {
    private var app: XCUIApplication!
    private let firstCard = XCTOSSignpostMetric(
        subsystem: "io.github.amemiya02.hayaki", category: "Study", name: "First Card"
    )

    override func setUp() async throws {
        continueAfterFailure = false
        let package = try XCTUnwrap(
            Bundle(for: Self.self).url(forResource: "collection", withExtension: "colpkg"),
            "The fixture collection package is missing from the UI test bundle"
        )
        app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["HAYAKI_UI_TEST_COLLECTION_PACKAGE"] = package.path
        app.launch()
    }

    func testContinueKeepsTheLoadedCardPage() {
        let opening = pageLoad()
        openGeography()
        XCTAssertTrue(app.buttons["show-answer"].waitForEnabled(timeout: 60))
        wait(for: [opening], timeout: 5)

        let continuing = pageLoad()
        continuing.isInverted = true
        finishDeck()
        XCTAssertFalse(app.webViews.staticTexts.firstMatch.exists, "Nothing of the last card is left")
        app.buttons["finished-continue"].tapPastPressGuard()
        XCTAssertTrue(app.buttons["show-answer"].waitForEnabled(timeout: 60))
        wait(for: [continuing], timeout: 1)
    }

    func testTimeToTheFirstCardOfADeck() {
        measure(metrics: [firstCard]) {
            openGeography()
            XCTAssertTrue(app.buttons["show-answer"].waitForEnabled(timeout: 60))
            close()
        }
    }

    func testTimeToTheFirstCardAfterContinue() {
        openGeography()
        finishDeck()
        close()
        measure(metrics: [firstCard]) {
            openGeography()
            XCTAssertTrue(app.buttons["finished-continue"].waitForExistence(timeout: 20))
            app.buttons["finished-continue"].tapPastPressGuard()
            XCTAssertTrue(app.buttons["show-answer"].waitForEnabled(timeout: 60))
            close()
        }
    }

    /// The app posts this, in debug builds, each time it loads the card page.
    private func pageLoad() -> XCTestExpectation {
        XCTDarwinNotificationExpectation(notificationName: "io.github.amemiya02.hayaki.card-page-load")
    }

    private func openGeography() {
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Geography")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 60))
        row.tap()
    }

    /// Easy takes each card out of today's study, so the deck runs out.
    private func finishDeck() {
        for _ in 0..<6 where !app.buttons["finished-continue"].waitForExistence(timeout: 3) {
            XCTAssertTrue(app.buttons["show-answer"].waitForEnabled(timeout: 20))
            app.buttons["show-answer"].tap()
            XCTAssertTrue(app.buttons["rating-easy"].waitForExistence(timeout: 10))
            app.buttons["rating-easy"].tap()
        }
        XCTAssertTrue(app.buttons["finished-continue"].exists)
    }

    private func close() {
        app.navigationBars.firstMatch.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["show-answer"].waitForNonExistence(timeout: 10))
    }
}
