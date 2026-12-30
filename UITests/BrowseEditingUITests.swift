import XCTest

/// Turning an iPhone Plus or Pro Max takes Browse from one column to two and
/// back. The note editor over it must keep what was typed, wherever it was
/// opened from.
@MainActor
final class BrowseEditingUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        let screen = XCUIScreen.main.screenshot().image.size
        guard UIDevice.current.userInterfaceIdiom == .phone, min(screen.width, screen.height) >= 414 else {
            throw XCTSkip("Only a Plus or Pro Max iPhone shows two columns when it is turned.")
        }
        let package = try XCTUnwrap(
            Bundle(for: BrowseEditingUITests.self).url(forResource: "collection", withExtension: "colpkg")
        )
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        app.launchEnvironment["HAYAKI_UI_TEST_COLLECTION_PACKAGE"] = package.path
        // A swipe to the left on a previewed card turns Answer Side Only on.
        let controls = #"{"bindings":[{"id":{"gesture":{"_0":"swipeLeft"}},"command":"answerOnly"}]}"#
        let data = Data(controls.utf8).map { String(format: "%02x", $0) }.joined()
        app.launchArguments += ["-AppleLanguages", "(en)", "-preview.controls", "<\(data)>"]
        app.launch()
        let browse = app.tabBars.buttons["Browse"]
        XCTAssertTrue(browse.waitForExistence(timeout: 60))
        browse.tap()
        XCTAssertTrue(firstResult.waitForExistence(timeout: 20))
    }

    override func tearDown() async throws {
        XCUIDevice.shared.orientation = .portrait
    }

    func testEditorOpenedFromTheListKeepsItsTextWhenTurned() {
        firstResult.press(forDuration: 1.2)
        tap(app.buttons["Edit Note"])
        assertTypedTextStays(turningTo: [.landscapeLeft, .portrait])
    }

    func testEditorOpenedFromCardInfoKeepsItsTextWhenTurned() {
        firstResult.tap()
        tap(app.navigationBars["Card Info"].buttons["Edit Note"])
        assertTypedTextStays(turningTo: [.landscapeLeft, .portrait])

        // Card Info is still open below.
        discardChanges()
        XCTAssertTrue(app.navigationBars["Card Info"].waitForExistence(timeout: 10))
    }

    func testEditorOpenedFromThePreviewKeepsItsTextWhenTurned() {
        // The preview is a column of its own here, which goes in portrait.
        turn(to: .landscapeLeft)
        firstResult.tap()
        tap(app.buttons["Preview Options"])
        tap(app.buttons["Edit Note"])
        assertTypedTextStays(turningTo: [.portrait, .landscapeLeft])

        // This preview was made under the open editor. A swipe reaches it.
        discardChanges()
        let card = app.webViews.firstMatch
        XCTAssertTrue(card.staticTexts.firstMatch.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Show Answer"].exists)
        card.swipeLeft()
        XCTAssertTrue(app.buttons["Show Question"].waitForExistence(timeout: 10))
    }

    private var firstResult: XCUIElement {
        app.descendants(matching: .any)["browse-result"].firstMatch
    }

    private func assertTypedTextStays(turningTo orientations: [UIDeviceOrientation]) {
        let field = app.descendants(matching: .any)["note-field-0"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        field.tap()
        field.typeText("marker")
        for orientation in orientations {
            turn(to: orientation)
            XCTAssertTrue(field.waitForExistence(timeout: 10))
            let text = field.value as? String ?? ""
            XCTAssertTrue(text.contains("marker"), text)
        }
    }

    private func discardChanges() {
        let editor = app.navigationBars["Edit Note"]
        editor.buttons["Close"].tap()
        tap(app.alerts["Discard Changes?"].buttons["Discard"])
        XCTAssertTrue(editor.waitForNonExistence(timeout: 10))
    }

    private func turn(to orientation: UIDeviceOrientation) {
        XCUIDevice.shared.orientation = orientation
        let window = app.windows.firstMatch
        let turned = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            MainActor.assumeIsolated { (window.frame.width > window.frame.height) == orientation.isLandscape }
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [turned], timeout: 10), .completed)
    }

    private func tap(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 10))
        element.tap()
    }
}
