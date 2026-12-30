import XCTest

/// The Home Screen Add Note quick action. SpringBoard's long-press menu is too
/// unreliable to drive from a UI test, so the app is launched as the quick
/// action would launch it (`HAYAKI_UI_TEST_QUICK_ACTION`).
@MainActor
final class AddNoteShortcutUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        let package = try XCTUnwrap(
            Bundle(for: AddNoteShortcutUITests.self).url(forResource: "collection", withExtension: "colpkg")
        )
        app = XCUIApplication()
        app.launchEnvironment["HAYAKI_UI_TEST_COLLECTION_PACKAGE"] = package.path
        app.launchEnvironment["HAYAKI_UI_TEST_QUICK_ACTION"] = "io.github.amemiya02.hayaki.add-note"
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    }

    func testAddNoteQuickActionOpensTheNoteEditorOnLaunch() throws {
        app.launch()

        let editor = app.navigationBars["Add Note"]
        XCTAssertTrue(editor.waitForExistence(timeout: 60))
        editor.buttons["Close"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["Decks"].waitForExistence(timeout: 10))
    }

    /// The editor opens over the study session, which is still there after it.
    func testAddNoteQuickActionOpensTheNoteEditorOverAStudySession() throws {
        app.launchEnvironment["HAYAKI_UI_TEST_QUICK_ACTION_IN_STUDY"] = "1"
        app.launch()
        let deck = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Geography")).firstMatch
        XCTAssertTrue(deck.waitForExistence(timeout: 60))
        deck.tap()

        let editor = app.navigationBars["Add Note"]
        XCTAssertTrue(editor.waitForExistence(timeout: 60))
        editor.buttons["Close"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons["show-answer"].waitForExistence(timeout: 10))
    }

    /// Add needs a first field; the banner after it takes the note back.
    func testAddingANoteOffersUndoWhichGivesTheTextBack() throws {
        app.launch()
        XCTAssertTrue(app.navigationBars["Add Note"].waitForExistence(timeout: 60))
        let front = field(0)
        XCTAssertTrue(front.waitForExistence(timeout: 20))
        let add = app.buttons["submit-note"]
        XCTAssertFalse(add.isEnabled, "Nothing is written yet")
        XCTAssertFalse(app.buttons["Bold"].exists, "The formatting bar waits for a field")
        attachScreen("Add Note, empty")

        front.tap()
        front.typeText("tener")
        XCTAssertTrue(app.buttons["Bold"].waitForExistence(timeout: 10))
        XCTAssertTrue(add.isEnabled)
        attachScreen("Add Note, writing")
        add.tap()

        let undo = app.buttons["undo-added-note"]
        if !undo.exists {
            XCTAssertTrue(undo.waitForExistence(timeout: 10))
        }
        XCTAssertNotEqual(front.value as? String, "tener", "The field is cleared for the next note")
        undo.tap()
        XCTAssertTrue(undo.waitForNonExistence(timeout: 10))
        XCTAssertEqual(front.value as? String, "tener")
        attachScreen("Add Note, after undo")
    }

    /// Each field holds its own tools, and the note's rows open their screens.
    func testFieldsHoldTheirToolsAndTheRowsOpenTagsAndCards() throws {
        app.launch()
        let front = field(0)
        XCTAssertTrue(front.waitForExistence(timeout: 60))
        front.tap()
        front.typeText("tener")

        let pin = app.buttons["sticky-field-0"]
        XCTAssertFalse(pin.isSelected)
        pin.tap()
        XCTAssertTrue(pin.wait(for: \.isSelected, toEqual: true, timeout: 10))

        app.buttons["attach-field-0"].tap()
        for item in ["Image", "Image from Files", "Paste Image", "Drawing", "Record Audio", "Audio File", "Video File"] {
            XCTAssertTrue(app.buttons[item].waitForExistence(timeout: 10), item)
        }
        attachScreen("Attach menu")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()

        let tags = element("note-tags")
        scroll(to: tags)
        tags.tap()
        let newTag = app.textFields["new-tag"]
        XCTAssertTrue(newTag.waitForExistence(timeout: 10))
        newTag.tap()
        newTag.typeText("verbs")
        // Going back keeps what was typed.
        app.navigationBars["Tags"].buttons.firstMatch.tap()
        XCTAssertTrue(tags.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["verbs"].waitForExistence(timeout: 10))

        let cards = element("note-cards")
        scroll(to: cards)
        attachScreen("Add Note, tags and cards")
        cards.tap()
        XCTAssertTrue(app.webViews.staticTexts["tener"].waitForExistence(timeout: 30))
    }

    private func field(_ index: Int) -> XCUIElement { element("note-field-\(index)") }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func scroll(to element: XCUIElement) {
        for _ in 0..<4 where !(element.exists && element.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(element.isHittable)
    }

    private func attachScreen(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
