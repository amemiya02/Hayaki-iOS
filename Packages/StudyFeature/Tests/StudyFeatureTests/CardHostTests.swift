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
        let page = PageEvents()
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(
            CardSchemeHandler(resources: CardResources(mediaFolder: folder.url)), forURLScheme: CardResources.scheme
        )
        configuration.userContentController.add(page, name: "hayaki")
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 700), configuration: configuration)
        webView.load(URLRequest(url: CardResources.hostPageURL))
        // The page reports its background once it has loaded.
        try await eventually(timeout: .seconds(20), "the page loaded") { !page.messages.isEmpty }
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
