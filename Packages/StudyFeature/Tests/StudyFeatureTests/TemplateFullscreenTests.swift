@testable import StudyFeature
import Testing

@Suite("Full-screen card templates")
struct TemplateFullscreenTests {
    @Test("The study bar's messages have a place in every full-screen mode")
    func messagePlacement() {
        #expect(TemplateFullscreen.standard.messagePlacement(isShowingCard: true) == .studyBar)
        #expect(TemplateFullscreen.buttonsAndMenu.messagePlacement(isShowingCard: true) == .besideActions)
        // Without the bar and the actions, a row of its own above the card.
        #expect(TemplateFullscreen.buttonsOnly.messagePlacement(isShowingCard: true) == .aboveCard)
        #expect(TemplateFullscreen.hidden.messagePlacement(isShowingCard: true) == .aboveCard)
    }

    @Test("Without a card the navigation bar is back, and the messages with it", arguments: [
        TemplateFullscreen.standard, .buttonsAndMenu, .buttonsOnly, .hidden,
    ])
    func withoutACard(mode: TemplateFullscreen) {
        #expect(mode.messagePlacement(isShowingCard: false) == .studyBar)
    }
}
