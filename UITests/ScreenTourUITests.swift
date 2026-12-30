import XCTest

/// Walks the main screens and saves a picture of each, to compare the
/// interface before and after a change. Skipped unless the test runner is
/// given a collection package:
///
///     TEST_RUNNER_HAYAKI_TOUR_PACKAGE=/path/to/collection.colpkg \
///     TEST_RUNNER_HAYAKI_TOUR_LANGUAGE=zh-Hans \
///     xcodebuild test -scheme Hayaki -only-testing:HayakiUITests/ScreenTourUITests …
///
/// Screens are found by position and identifier, never by their words, so the
/// tour works in every language.
@MainActor
final class ScreenTourUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = true
        let environment = ProcessInfo.processInfo.environment
        guard let package = environment["HAYAKI_TOUR_PACKAGE"] else {
            throw XCTSkip("The tour runs only when TEST_RUNNER_HAYAKI_TOUR_PACKAGE is set.")
        }
        let language = environment["HAYAKI_TOUR_LANGUAGE"] ?? "en"
        app = XCUIApplication()
        app.launchEnvironment["HAYAKI_UI_TEST_COLLECTION_PACKAGE"] = package
        app.launchArguments += ["-AppleLanguages", "(\(language))"]
        if let size = environment["HAYAKI_TOUR_TEXT_SIZE"] {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", size]
        }
        app.launch()
    }

    func testMainSections() throws {
        XCTAssertTrue(app.buttons["study-action"].waitForExistence(timeout: 60))
        shoot("01 decks")
        for (index, name) in [(1, "02 browse"), (2, "03 stats"), (3, "04 more")] {
            open(section: index)
            sleep(2)
            shoot(name)
            guard index > 1 else { continue }
            for page in 1...(index == 2 ? 4 : 1) {
                app.swipeUp(velocity: .slow)
                sleep(1)
                shoot("\(name)-\(page)")
            }
        }
    }

    func testStudyAndEditor() throws {
        let study = app.buttons["study-action"]
        XCTAssertTrue(study.waitForExistence(timeout: 60))
        app.buttons["add-note"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["note-field-0"].firstMatch.waitForExistence(timeout: 15))
        shoot("05 add note")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(study.waitForExistence(timeout: 10))
        study.tap()
        let showAnswer = app.buttons["show-answer"]
        XCTAssertTrue(showAnswer.waitForExistence(timeout: 30))
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: showAnswer)
        waitForExpectations(timeout: 30)
        shoot("06 question")
        showAnswer.tap()
        let good = app.buttons["rating-good"]
        XCTAssertTrue(good.waitForExistence(timeout: 15))
        shoot("07 answer")
        good.tap()
        XCTAssertTrue(showAnswer.waitForExistence(timeout: 15))
        shoot("08 after rating")
    }

    private func open(section index: Int) {
        if app.tabBars.firstMatch.exists {
            app.tabBars.buttons.element(boundBy: index).tap()
        } else {
            app.collectionViews.firstMatch.cells.element(boundBy: index).tap()
        }
    }

    private func shoot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
