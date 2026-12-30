import HayakiAppearance
import SwiftUI

public enum StudyDisplayPreferences {
    public static let focusTypedAnswerKey = "hayaki.reviewer.focusTypedAnswer"
    public static let inspectCardContentKey = "hayaki.developer.inspectCardContent"
}

/// A card side for the card host page to show.
struct CardDisplay: Equatable, Encodable {
    let html: String
    let css: String
    let bodyClass: String
    let isAnswer: Bool
    /// Which card this is, so showing the same side of another card with
    /// identical HTML still counts as a change.
    let cardID: Int64
    let presentation: Int

    init(_ card: StudyCard, isAnswer: Bool, presentation: Int = 0) {
        self.init(
            html: isAnswer ? card.answer.html : card.question.html,
            css: card.css, bodyClass: card.bodyClass, isAnswer: isAnswer, cardID: card.id, presentation: presentation
        )
    }

    init(html: String, css: String, bodyClass: String, isAnswer: Bool, cardID: Int64, presentation: Int = 0) {
        self.html = html
        self.css = css
        self.bodyClass = bodyClass
        self.isAnswer = isAnswer
        self.cardID = cardID
        self.presentation = presentation
    }

    /// Whether the side can start a script.
    var canRunScripts: Bool {
        html.range(
            of: #"<script|[\s/"']on\w+\s*=|javascript:"#, options: [.regularExpression, .caseInsensitive]
        ) != nil
    }

    /// Which side of which showing of the card this is.
    var side: ShownSide {
        ShownSide(cardID: cardID, isAnswer: isAnswer, presentation: presentation)
    }

    /// The page reads only these.
    private enum CodingKeys: String, CodingKey {
        case html, css, bodyClass, isAnswer
    }
}

#if os(iOS)
import OSLog
import WebKit

@MainActor
struct CardTemplateContext {
    let cardID: Int64
    let isAnswer: Bool
    let isCurrent: () -> Bool
    let emit: (String, TemplateReply) -> Void
}

/// Draws a card in a web view, on Hayaki's own card host page
/// (`CardHost.html`); everything around the card is native (ADR 0004).
///
/// The page is loaded once and each side is handed to it, so turning a card
/// over or moving to the next one, even in another deck, does not reload the
/// page. It can load before there is a card to show. The page, the
/// collection's media and the bundled MathJax come through the card URL
/// scheme (`CardResources`), never from the network.
struct CardWebView: UIViewRepresentable {
    @Environment(\.hayakiTheme) private var theme
    @AppStorage(StudyDisplayPreferences.focusTypedAnswerKey) private var focusTypedAnswer = true
    #if DEBUG
    @AppStorage(StudyDisplayPreferences.inspectCardContentKey) private var inspectCardContent = false
    #endif
    /// The side to show, or nil to leave the page empty.
    let display: CardDisplay?
    /// Whether a card with maths is coming.
    var expectsMaths = false
    /// The collection's media folder, which the card's images, sounds and
    /// fonts come from.
    let mediaFolder: URL
    /// The card's zoom, which follows the learner's text size.
    let zoom: CGFloat
    /// The height of controls floating over the bottom of the card, which the
    /// card's content can scroll beneath but must be able to scroll above.
    var bottomInset: CGFloat = 0
    var reviewer: ReviewerWebOptions? = nil
    /// Called for what the learner does on the card.
    var onTemplateRequest: ((TemplateRequest, CardTemplateContext) async -> TemplateReply)? = nil
    let onEvent: (CardPageEvent) -> Void
    let customScheduling: CustomSchedulingRequest?
    let onCustomSchedule: (UUID, String?) -> Void
    @AppStorage(CardTemplatePreference.externalApps) private var allowsExternalApps = false
    @AppStorage(CardGlyphStyle.preferenceKey) private var glyphStyle = CardGlyphStyle.default

    init(
        display: CardDisplay?, expectsMaths: Bool = false, mediaFolder: URL, zoom: CGFloat, bottomInset: CGFloat = 0,
        reviewer: ReviewerWebOptions? = nil,
        onTemplateRequest: ((TemplateRequest, CardTemplateContext) async -> TemplateReply)? = nil,
        customScheduling: CustomSchedulingRequest? = nil,
        onCustomSchedule: @escaping (UUID, String?) -> Void = { _, _ in },
        onEvent: @escaping (CardPageEvent) -> Void
    ) {
        self.display = display
        self.expectsMaths = expectsMaths
        self.mediaFolder = mediaFolder
        self.zoom = zoom
        self.bottomInset = bottomInset
        self.reviewer = reviewer
        self.onTemplateRequest = onTemplateRequest
        self.onEvent = onEvent
        self.customScheduling = customScheduling
        self.onCustomSchedule = onCustomSchedule
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(context.coordinator, name: Coordinator.messageHandler)
        configuration.userContentController.addScriptMessageHandler(
            context.coordinator, contentWorld: .page, name: Coordinator.templateHandler
        )
        if reviewer != nil,
           let url = Bundle.module.url(forResource: "ReviewerInput", withExtension: "js"),
           let source = try? String(contentsOf: url, encoding: .utf8) {
            configuration.userContentController.add(
                context.coordinator, contentWorld: .defaultClient, name: Coordinator.inputHandler
            )
            configuration.userContentController.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient)
            )
        }
        configuration.setURLSchemeHandler(
            CardSchemeHandler(resources: CardResources(mediaFolder: mediaFolder)),
            forURLScheme: CardResources.scheme
        )
        configuration.dataDetectorTypes = []
        configuration.allowsInlineMediaPlayback = true
        // Audio and video a card's own HTML starts may play, as on desktop.
        configuration.mediaTypesRequiringUserActionForPlayback = []
        let webView = WKWebView(frame: .zero, configuration: configuration)
        // Before the page has drawn, and wherever the card sets no
        // background, the screen's own background shows.
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.navigationDelegate = context.coordinator
        #if DEBUG
        webView.isInspectable = inspectCardContent
        #endif
        context.coordinator.webView = webView
        context.coordinator.updateHostConfig(Coordinator.CardHostConfig(
            theme: theme,
            language: glyphStyle.cardLanguage(appLanguage: CardGlyphStyle.appLanguage),
            zoom: zoom,
            bottomInset: bottomInset
        ))
        context.coordinator.loadHostPage()
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onEvent = onEvent
        context.coordinator.onTemplateRequest = onTemplateRequest
        context.coordinator.allowsExternalApps = allowsExternalApps
        context.coordinator.updateHostConfig(Coordinator.CardHostConfig(
            theme: theme,
            language: glyphStyle.cardLanguage(appLanguage: CardGlyphStyle.appLanguage),
            zoom: zoom,
            bottomInset: bottomInset
        ))
        if webView.scrollView.verticalScrollIndicatorInsets.bottom != bottomInset {
            webView.scrollView.verticalScrollIndicatorInsets.bottom = bottomInset
        }
        #if DEBUG
        webView.isInspectable = inspectCardContent
        #endif
        context.coordinator.focusTypedAnswer = focusTypedAnswer
        context.coordinator.updateReviewer(reviewer)
        context.coordinator.show(display)
        if expectsMaths { context.coordinator.expectMaths() }
        context.coordinator.schedule(customScheduling, completion: onCustomSchedule)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: Coordinator.messageHandler)
        webView.configuration.userContentController.removeScriptMessageHandler(forName: Coordinator.templateHandler)
        coordinator.stop()
        webView.navigationDelegate = nil
        webView.configuration.userContentController.removeScriptMessageHandler(
            forName: Coordinator.inputHandler, contentWorld: .defaultClient
        )
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler, WKScriptMessageHandlerWithReply {
        static let messageHandler = "hayaki"
        static let templateHandler = "hayakiTemplate"
        static let inputHandler = "hayakiReviewerInput"
        private var reviewer: ReviewerWebOptions?
        private var command: ReviewerWebCommand?
        private var schedulingRequest: CustomSchedulingRequest?
        private var sentSchedule: UUID?
        private var schedulingCompletion: (UUID, String?) -> Void = { _, _ in }

        weak var webView: WKWebView?
        var focusTypedAnswer = true
        var onEvent: (CardPageEvent) -> Void = { _ in }
        var onTemplateRequest: ((TemplateRequest, CardTemplateContext) async -> TemplateReply)?
        var allowsExternalApps = false
        private var templateToken: String?
        private var reloaded: CardDisplay?
        private var awaitingTemplateRequests = 0
        /// The side the page should show.
        private var wanted: CardDisplay?
        /// The side last handed to the page.
        private var shown: CardDisplay?
        private var pageLoaded = false
        /// Whether a side shown on this page could start a script.
        private var mayRunScripts = false
        private var expectsMaths = false
        private var navigation: WKNavigation?
        private var renderDeadline: Task<Void, Never>?
        private var retries = 0
        private var hostFailed = false
        private var hostConfig: CardHostConfig?

        func loadHostPage() {
            pageLoaded = false
            mayRunScripts = false
            expectsMaths = false
            sentSchedule = nil
            invalidateTemplate()
            shown = nil
            #if DEBUG
            // Counted by StudyPerformanceUITests.
            CFNotificationCenterPostNotification(
                CFNotificationCenterGetDarwinNotifyCenter(),
                CFNotificationName("io.github.amemiya02.hayaki.card-page-load" as CFString), nil, nil, true
            )
            #endif
            navigation = webView?.load(URLRequest(url: CardResources.hostPageURL))
            waitForRendering()
        }

        func stop() {
            renderDeadline?.cancel()
            renderDeadline = nil
            invalidateTemplate()
        }

        private func waitForRendering() {
            renderDeadline?.cancel()
            renderDeadline = Task { [weak self] in
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled else { return }
                self?.recoverHost()
            }
        }

        private func recoverHost() {
            stop()
            guard !hostFailed else { return }
            guard retries == 0 else {
                hostFailed = true
                pageLoaded = false
                Self.log.error("The card host did not render after reloading.")
                onEvent(.unavailable)
                return
            }
            retries += 1
            loadHostPage()
        }

        func updateReviewer(_ options: ReviewerWebOptions?) {
            guard reviewer != options else { return }
            reviewer = options
            sendReviewerOptions()
        }

        private func sendReviewerOptions() {
            guard pageLoaded, let reviewer, let webView else { return }
            webView.callAsyncJavaScript(
                "window.hayakiReviewerKeys = keys; document.body.style.setProperty('--reviewer-image-zoom', imageZoom); document.body.classList.toggle('reviewer-centered', centered); document.body.classList.toggle('reviewer-hide-audio', hideAudio); document.body.classList.toggle('reviewer-reduced-motion', reducedMotion);",
                arguments: [
                    "keys": reviewer.keySignatures, "imageZoom": reviewer.imageZoom, "centered": reviewer.centerVertically,
                    "hideAudio": reviewer.hidesAudioButtons, "reducedMotion": reviewer.reducedMotion,
                ],
                in: nil, in: .defaultClient, completionHandler: nil
            )
            if let requested = reviewer.command, command != requested {
                command = requested
                webView.evaluateJavaScript(requested.javascript)
            }
        }

        func schedule(_ request: CustomSchedulingRequest?, completion: @escaping (UUID, String?) -> Void) {
            schedulingRequest = request
            schedulingCompletion = completion
            sendScheduleIfReady()
        }

        private func sendScheduleIfReady() {
            guard pageLoaded, let webView, let request = schedulingRequest, sentSchedule != request.id else { return }
            sentSchedule = request.id
            webView.callAsyncJavaScript(
                request.javascript,
                arguments: ["statesJSON": request.statesJSON, "contextJSON": request.contextJSON],
                in: nil, in: WKContentWorld.world(name: "Hayaki Scheduling")
            ) { [weak self] result in
                guard let self, schedulingRequest?.id == request.id else { return }
                schedulingCompletion(request.id, (try? result.get()) as? String)
            }
        }

        struct CardHostConfig: Equatable {
            let theme: HayakiTheme
            let language: String
            let zoom: CGFloat
            let bottomInset: CGFloat
        }

        /// Applies appearance, language, CSS zoom, and bottom inset in a single
        /// `WKWebView` IPC call instead of four separate round-trips.
        func updateHostConfig(_ config: CardHostConfig) {
            guard hostConfig != config else { return }
            let themeChanged = hostConfig?.theme != config.theme
            hostConfig = config
            if themeChanged {
                webView?.overrideUserInterfaceStyle = config.theme.appearance == .light ? .light : .dark
            }
            sendHostConfig()
        }

        private func sendHostConfig() {
            guard pageLoaded, let config = hostConfig, let webView else { return }
            let canvas = String(format: "#%06X", config.theme.canvasRGB)
            let accent = String(format: "#%06X", config.theme.accentRGB)
            webView.callAsyncJavaScript(
                "window.hayaki.configure({ canvas, legacyDark, accent, lang, zoom, bottomInset });",
                arguments: [
                    "canvas": canvas,
                    "legacyDark": config.theme.appearance == .dark,
                    "accent": accent,
                    "lang": config.language,
                    "zoom": Double(config.zoom),
                    "bottomInset": Double(config.bottomInset),
                ],
                in: nil, in: .page, completionHandler: nil
            )
        }

        func show(_ display: CardDisplay?) {
            let changed = wanted != display
            if changed { reloaded = nil }
            wanted = display
            if display == nil {
                if changed { clear() }
            } else if hostFailed && changed {
                hostFailed = false
                retries = 0
                loadHostPage()
            } else {
                sendIfReady()
            }
        }

        /// Takes the last card off the page. A script can go on playing or
        /// speaking after its card, so the page of one is loaded again;
        /// otherwise the same page waits for the next deck.
        private func clear() {
            invalidateTemplate()
            shown = nil
            guard pageLoaded, let webView else { return }
            webView.endEditing(true)
            webView.scrollView.showsHorizontalScrollIndicator = true
            webView.scrollView.showsVerticalScrollIndicator = true
            if mayRunScripts {
                loadHostPage()
            } else {
                renderDeadline?.cancel()
                renderDeadline = nil
                webView.callAsyncJavaScript(
                    "window.hayaki.clear();", arguments: [:], in: nil, in: .page, completionHandler: nil
                )
            }
        }

        func expectMaths() {
            guard pageLoaded, !expectsMaths, let webView else { return }
            expectsMaths = true
            webView.callAsyncJavaScript(
                "window.hayaki.expectMaths();", arguments: [:], in: nil, in: .page, completionHandler: nil
            )
        }

        private func sendIfReady() {
            guard pageLoaded, let wanted, wanted != shown, let webView else { return }
            guard let json = try? JSONEncoder().encode(wanted), let argument = String(data: json, encoding: .utf8) else {
                return
            }
            let token = UUID().uuidString
            templateToken = token
            awaitingTemplateRequests = 0
            shown = wanted
            mayRunScripts = mayRunScripts || wanted.canRunScripts
            waitForRendering()
            webView.callAsyncJavaScript(
                "window.hayaki.show(JSON.parse(payload), token, focus);",
                arguments: ["payload": argument, "token": token, "focus": focusTypedAnswer],
                in: nil, in: .page
            ) { [weak self] result in
                guard let self, templateToken == token else { return }
                if case .failure(let error) = result {
                    Self.log.error("The card host page could not show a card: \(error, privacy: .public)")
                    recoverHost()
                }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard self.navigation === navigation, !hostFailed else { return }
            pageLoaded = true
            sendHostConfig()
            if wanted == nil {
                renderDeadline?.cancel()
                renderDeadline = nil
            } else {
                sendIfReady()
            }
            sendScheduleIfReady()
            sendReviewerOptions()
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
            didFail(navigation, with: error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
            didFail(navigation, with: error)
        }

        private func didFail(_ navigation: WKNavigation?, with error: any Error) {
            guard self.navigation === navigation else { return }
            Self.log.error("The card host page did not load: \(error, privacy: .public)")
            recoverHost()
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            Self.log.error("The card web view's content process ended; reloading")
            recoverHost()
        }

        private static let log = Logger(subsystem: "io.github.amemiya02.hayaki", category: "CardWebView")

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            if Self.isHost(url) {
                decisionHandler(.allow)
                return
            }
            // A card can link to a site, but the site opens in the user's browser.
            if navigationAction.navigationType == .linkActivated,
               navigationAction.sourceFrame.isMainFrame, let scheme = url.scheme?.lowercased() {
                let isWeb = scheme == "http" || scheme == "https"
                let isLocal = ["file", "data", "blob", "about", "javascript", CardResources.scheme].contains(scheme)
                if isWeb || (allowsExternalApps && !isLocal) {
                    UIApplication.shared.open(url)
                }
            }
            decisionHandler(.cancel)
        }

        private static func isHost(_ url: URL) -> Bool {
            url.scheme == CardResources.scheme && url.host == CardResources.hostPageURL.host &&
                (url.path.isEmpty || url.path == "/") && url.query == nil
        }

        func invalidateTemplate() {
            templateToken = nil
            awaitingTemplateRequests = 0
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage,
            replyHandler: @escaping @MainActor (Any?, String?) -> Void
        ) {
            guard message.name == Self.templateHandler, message.frameInfo.isMainFrame,
                  let url = message.frameInfo.request.url, Self.isHost(url),
                  let pageToken = templateToken,
                  let body = message.body as? [String: Any], body["token"] as? String == pageToken,
                  let display = shown, let request = TemplateRequest(message: body)
            else {
                replyHandler(TemplateReply.unavailable.message, nil)
                return
            }
            guard request.isValid else {
                replyHandler(TemplateReply.invalid.message, nil)
                return
            }
            if request.command == "reloadPage" {
                guard reloaded != display else {
                    replyHandler(TemplateReply.unavailable.message, nil)
                    return
                }
                reloaded = display
                replyHandler(TemplateReply.accepted.message, nil)
                shown = nil
                sendIfReady()
                return
            }
            if request.command == "enableHorizontalScrollbar" || request.command == "enableVerticalScrollbar" {
                guard let scrollView = webView?.scrollView else {
                    replyHandler(TemplateReply.unavailable.message, nil)
                    return
                }
                let visible = request.data?.caseInsensitiveCompare("true") == .orderedSame
                if request.command == "enableHorizontalScrollbar" {
                    scrollView.showsHorizontalScrollIndicator = visible
                } else {
                    scrollView.showsVerticalScrollIndicator = visible
                }
                replyHandler(TemplateReply.accepted.message, nil)
                return
            }
            guard awaitingTemplateRequests < 16, let onTemplateRequest else {
                replyHandler(TemplateReply.unavailable.message, nil)
                return
            }
            awaitingTemplateRequests += 1
            Task { [self] in
                guard pageToken == templateToken else {
                    replyHandler(TemplateReply.unavailable.message, nil)
                    return
                }
                let context = CardTemplateContext(
                    cardID: display.cardID, isAnswer: display.isAnswer,
                    isCurrent: { [weak self] in self?.templateToken == pageToken },
                    emit: { [weak self] name, result in
                        guard let self, templateToken == pageToken else { return }
                        webView?.callAsyncJavaScript(
                            "hayakiTemplate.emit(token, name, result)",
                            arguments: ["token": pageToken, "name": name, "result": result.message],
                            in: nil, in: .page, completionHandler: nil
                        )
                    }
                )
                let result = await onTemplateRequest(request, context)
                if pageToken == templateToken { awaitingTemplateRequests -= 1 }
                replyHandler(result.message, nil)
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame else { return }
            if message.name == Self.inputHandler {
                if let input = ReviewerWebInput(message.body) { onEvent(.reviewer(input)) }
            } else if message.name == Self.messageHandler,
                      let body = message.body as? [String: Any],
                      let token = body["rendered"] as? String {
                guard token == templateToken, let shown else { return }
                renderDeadline?.cancel()
                renderDeadline = nil
                retries = 0
                onEvent(.rendered(shown))
            } else if let event = CardPageEvent(message: message.body) {
                onEvent(event)
            }
        }
    }
}

struct CardHostFailure: View {
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label {
                Text("Could Not Display Card", bundle: .module)
            } icon: {
                Image(systemName: "rectangle.slash")
            }
        } actions: {
            Button(action: retry) { Text("Retry", bundle: .module) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
    }
}
#endif

/// What the learner does on the card host page.
enum CardPageEvent: Equatable {
    /// The side is drawn and visible on the page.
    case rendered(CardDisplay)
    case unavailable
    /// A tap on the card, not on a link or control.
    case tap
    case reviewer(ReviewerWebInput)
    /// A tap on a replay button, by its id such as `q:0`.
    case play(String)
    /// The text in a typed-answer field, after it changed.
    case typed(String)
    /// Return pressed in a typed-answer field.
    case submitTypedAnswer
    /// The page's own opaque background after a side or the colour scheme
    /// changed, or nil when it has none and the screen's background shows.
    case background(CardCanvasColor?)

    /// The event a message the page posted stands for.
    init?(message: Any) {
        if message as? String == "tap" {
            self = .tap
        } else if let message = message as? [String: Any] {
            if let id = message["play"] as? String {
                self = .play(id)
            } else if let text = message["typed"] as? String {
                self = .typed(text)
            } else if message["submit"] != nil {
                self = .submitTypedAnswer
            } else if let css = message["background"] as? String {
                self = .background(CardCanvasColor(css: css))
            } else {
                return nil
            }
        } else {
            return nil
        }
    }
}

/// The card page's background, so the study screen around the card (beside
/// the readable column on iPad, under the answer bar) matches it.
struct CardCanvasColor: Equatable {
    let red: Double
    let green: Double
    let blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// A computed CSS colour such as `rgb(255, 255, 255)`; nil unless it is
    /// fully opaque.
    init?(css: String) {
        let text = css.trimmingCharacters(in: .whitespaces).lowercased()
        guard let open = text.firstIndex(of: "("), text.hasSuffix(")"),
              ["rgb", "rgba"].contains(text[..<open]) else { return nil }
        let inner = text[text.index(after: open)..<text.index(before: text.endIndex)]
        let parts = inner.split(whereSeparator: { ", /".contains($0) }).compactMap { Double($0) }
        guard parts.count == 3 || parts.count == 4,
              parts.count == inner.split(whereSeparator: { ", /".contains($0) }).count,
              parts.count == 3 || parts[3] >= 1 else { return nil }
        self.init(red: parts[0] / 255, green: parts[1] / 255, blue: parts[2] / 255)
    }

    var color: Color {
        Color(.sRGB, red: red, green: green, blue: blue)
    }
}

/// Physical input crosses the web boundary from an isolated WebKit content world.
enum ReviewerWebInput: Equatable {
    case tap(Double, Double)
    case swipe(Double, Double, Double)
    case input(ReviewerInput)
    /// Whether a text field on the card (an input, text area, select or
    /// editable element) has focus.
    case editing(Bool)

    init?(_ body: Any) {
        guard let values = body as? [String: Any] else { return nil }
        if let x = values["tapX"] as? Double, let y = values["tapY"] as? Double, x.isFinite, y.isFinite {
            self = .tap(x, y)
        } else if let dx = values["dx"] as? Double, let dy = values["dy"] as? Double,
                  let time = values["time"] as? Double {
            self = .swipe(dx, dy, time)
        } else if let key = values["key"] as? String, let modifiers = values["modifiers"] as? [String] {
            self = .input(.key(key, modifiers: Set(modifiers.compactMap(ReviewerKey.Modifier.init(rawValue:)))))
        } else if let editing = values["editing"] as? Bool {
            self = .editing(editing)
        } else if let count = values["fingers"] as? Int, (2...4).contains(count) {
            self = .input(.gesture([.twoFingerTap, .threeFingerTap, .fourFingerTap][count - 2]))
        } else {
            return nil
        }
    }
}

struct ReviewerWebOptions: Equatable {
    let keySignatures: [String]
    var imageZoom = 1.0
    var centerVertically = false
    var hidesAudioButtons = false
    var reducedMotion = false
    let command: ReviewerWebCommand?
}

/// A native reviewer button may scroll or request an existing template hook.
struct ReviewerWebCommand: Equatable {
    var id = UUID()
    let javascript: String
}
