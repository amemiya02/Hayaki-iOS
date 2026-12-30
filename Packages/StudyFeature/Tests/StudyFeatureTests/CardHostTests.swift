import CollectionTesting
import Foundation
@testable import StudyFeature
import Testing
import WebKit

@MainActor
@Suite("The card host page", .timeLimit(.minutes(1)))
struct CardHostTests {
    @Test("Return submits a typed answer, but not the Return that confirms a Japanese or Chinese conversion")
    func returnWhileConverting() async throws {
        let folder = try TemporaryFolder()
        let (webView, page) = try await loadHostPage(mediaFolder: folder.url)
        _ = try await webView.callAsyncJavaScript("""
            hayaki.show({ html: '<input id="typeans">', css: "", bodyClass: "card", isAnswer: false }, "side");
            """, contentWorld: .page)
        try await eventually("the typed-answer field shown") { page.messages.contains { $0["rendered"] != nil } }

        /// Presses Return with this text in the field.
        func pressReturn(_ text: String, _ event: [String: Any]) async throws {
            let seen = try await webView.callAsyncJavaScript("""
                const field = document.querySelector("input#typeans");
                field.value = text;
                const press = new KeyboardEvent("keydown", { key: "Enter", bubbles: true, cancelable: true, ...event });
                field.dispatchEvent(press);
                return { isComposing: press.isComposing, keyCode: press.keyCode };
                """, arguments: ["text": text, "event": event], contentWorld: .page) as? [String: Any]
            #expect(seen?["isComposing"] as? Bool == (event["isComposing"] as? Bool ?? false))
            #expect(seen?["keyCode"] as? Int == event["keyCode"] as? Int)
        }
        try await pressReturn("にほn", ["isComposing": true, "keyCode": 229])
        // WebKit ends the conversion before the key press that confirms it.
        try await pressReturn("日本", ["keyCode": 229])
        try await pressReturn("日本語", ["keyCode": 13])

        try await eventually("the answer submitted") { page.events.last == .submitTypedAnswer }
        #expect(page.events.filter { $0 != .background(nil) } == [.typed("日本語"), .submitTypedAnswer])
    }

    @Test("After the last card the page is left empty, with nothing of the card's look, and shows the next deck's first card")
    func clearing() async throws {
        let folder = try TemporaryFolder()
        let (webView, page) = try await loadHostPage(mediaFolder: folder.url)
        func show(_ html: String, css: String = "", token: String) async throws {
            _ = try await webView.callAsyncJavaScript(
                "hayaki.show({ html, css, bodyClass: 'card card1', isAnswer: false }, token);",
                arguments: ["html": html, "css": css, "token": token], contentWorld: .page
            )
        }
        func body() async throws -> String {
            try await webView.callAsyncJavaScript(
                "return document.body.className + '|' + document.getElementById('qa').innerHTML;", contentWorld: .page
            ) as? String ?? ""
        }
        try await show("last", css: "body { background: rgb(1, 2, 3); }", token: "last")
        try await eventually("the last card shown") { page.events.last == .background(CardCanvasColor(css: "rgb(1, 2, 3)")) }
        // Asked for while a side is still being drawn, which must not come back.
        try await show("late", css: "body { background: rgb(4, 5, 6); }", token: "late")
        _ = try await webView.callAsyncJavaScript("hayaki.clear();", contentWorld: .page)

        try await eventually("the page cleared") {
            page.messages.contains { $0["rendered"] as? String == "late" } && page.events.last == .background(nil)
        }
        #expect(try await body().hasSuffix("|"))
        #expect(try await !body().contains("card1"))

        try await show("first", token: "first")
        try await eventually("the next card shown") { page.messages.last?["rendered"] as? String == "first" }
        #expect(try await body().hasSuffix("card1|first"))
    }

    @Test("MathJax is ready before a card with maths is shown when the page is told to expect one")
    func expectingMaths() async throws {
        let folder = try TemporaryFolder()
        let (webView, page) = try await loadHostPage(mediaFolder: folder.url)
        let loaded = try await webView.callAsyncJavaScript(
            "hayaki.expectMaths(); while (!window.MathJax?.startup?.promise) await new Promise(r => setTimeout(r, 10)); return document.scripts.length;",
            contentWorld: .page
        ) as? Int
        _ = try await webView.callAsyncJavaScript(
            #"hayaki.show({ html: "\\(x^2\\)", css: "", bodyClass: "card", isAnswer: false }, "maths");"#, contentWorld: .page
        )
        try await eventually("the maths shown") { page.messages.contains { $0["rendered"] as? String == "maths" } }
        let drawn = try await webView.callAsyncJavaScript(
            "return document.querySelector('mjx-container') ? document.scripts.length : 0;", contentWorld: .page
        ) as? Int
        #expect(loaded != nil && drawn == loaded, "typeset, without loading MathJax again")
    }

    private func loadHostPage(mediaFolder: URL) async throws -> (WKWebView, PageEvents) {
        let page = PageEvents()
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(
            CardSchemeHandler(resources: CardResources(mediaFolder: mediaFolder)), forURLScheme: CardResources.scheme
        )
        configuration.userContentController.add(page, name: "hayaki")
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 700), configuration: configuration)
        webView.appearance = NSAppearance(named: .aqua)
        webView.load(URLRequest(url: CardResources.hostPageURL))
        // The page reports its background once it has loaded.
        try await eventually(timeout: .seconds(20), "the page loaded") { !page.messages.isEmpty }
        return (webView, page)
    }
}

/// What the page posts to the study screen.
@MainActor
private final class PageEvents: NSObject, WKScriptMessageHandler {
    private(set) var messages: [[String: Any]] = []
    var events: [CardPageEvent] { messages.compactMap(CardPageEvent.init(message:)) }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if let body = message.body as? [String: Any] { messages.append(body) }
    }
}
