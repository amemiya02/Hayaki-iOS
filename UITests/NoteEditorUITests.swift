import XCTest

/// What the learner writes is stored as typed, and outlives the app.
@MainActor
final class NoteEditorUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        // The same collection at every launch of one test.
        app.launchEnvironment["HAYAKI_UI_TEST_EMPTY_COLLECTION"] = UUID().uuidString
    }

    /// Smart Punctuation is on in a new simulator, as on a new iPhone.
    func testTheTemplateEditorKeepsQuotesAndDashesStraight() {
        app.launch()
        let more = app.tabBars.buttons["More"]
        XCTAssertTrue(more.waitForExistence(timeout: 60))
        more.tap()
        tap(button("Note Types"))
        tap(button("Basic"))
        tap(button("Card 1"))

        let source = app.textViews["Template Source"]
        XCTAssertTrue(source.waitForExistence(timeout: 20))
        source.tap()
        source.typeText(#"<i class="word">it's</i><!-- -->"#)
        let text = source.value as? String ?? ""
        XCTAssertTrue(text.contains(#"<i class="word">it's</i><!-- -->"#), text)
        attachScreen("Template source")

        app.buttons["Save"].tap()
        XCTAssertTrue(source.waitForNonExistence(timeout: 20))
        tap(button("Card 1"))
        XCTAssertTrue(source.waitForExistence(timeout: 20))
        XCTAssertEqual(source.value as? String, text, "It is stored as typed")
    }

    func testAToolbarButtonKeepsQuotesAndDashesStraight() {
        app.launchEnvironment["HAYAKI_UI_TEST_QUICK_ACTION"] = "io.github.amemiya02.hayaki.add-note"
        app.launch()
        let front = app.descendants(matching: .any)["note-field-0"].firstMatch
        XCTAssertTrue(front.waitForExistence(timeout: 60))
        front.tap()
        // At the end of a bar that scrolls sideways, which the tap does.
        app.buttons["Add Toolbar Button"].tap()

        let fields = app.alerts["Toolbar Button"].textFields
        XCTAssertTrue(fields.element(boundBy: 2).waitForExistence(timeout: 20))
        for (index, html) in [(1, #"<i class="word">it's "#), (2, "</i><!-- -->")] {
            let field = fields.element(boundBy: index)
            field.tap()
            field.typeText(html)
            XCTAssertEqual(field.value as? String, html)
        }
        attachScreen("Toolbar button")
    }

    func testANoteBeingWrittenOutlivesTheApp() {
        app.launchEnvironment["HAYAKI_UI_TEST_QUICK_ACTION"] = "io.github.amemiya02.hayaki.add-note"
        app.launch()
        let front = app.descendants(matching: .any)["note-field-0"].firstMatch
        XCTAssertTrue(front.waitForExistence(timeout: 60))
        let discard = app.buttons["discard-restored-draft"]
        XCTAssertFalse(discard.exists)
        front.tap()
        front.typeText("tener")

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10))
        app.terminate()
        app.launch()

        XCTAssertTrue(discard.waitForExistence(timeout: 60))
        XCTAssertEqual(front.value as? String, "tener")
        attachScreen("Draft restored")
        discard.tap()
        XCTAssertTrue(discard.waitForNonExistence(timeout: 10))
        XCTAssertNotEqual(front.value as? String, "tener")
        attachScreen("Draft discarded")
    }

    private func button(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
    }

    private func tap(_ element: XCUIElement) {
        for _ in 0..<5 where !(element.waitForExistence(timeout: 5) && element.isHittable) { app.swipeUp() }
        element.tap()
    }

    private func attachScreen(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
