import CollectionStore
import CollectionTesting
import Foundation
@testable import StudyFeature
import Testing

@MainActor
@Suite("Audio on cards", .timeLimit(.minutes(1)))
struct CardAudioTests {
    @Test("The fixture card with audio on its back plays it when the answer is shown, from the media folder")
    func fixtureAudioOnAnswer() async throws {
        try await withTemporaryCollection { store in
            try await store.importFixture(.basicDeck)
            let session = try await store.studySession(ofCardsMatching: "adiós")

            let question = try #require(session.state.question)
            #expect(question.question.audio.isEmpty)
            #expect(session.soundsToAutoplay().isEmpty)

            session.showAnswer()

            let adios = store.location.mediaFolder.appendingPathComponent("adios.m4a")
            #expect(session.soundsToAutoplay() == [.file(adios)])
            let answer = try #require(session.state.answer).answer
            // The core's [sound:adios.m4a] became a replay button for it.
            #expect(!answer.html.contains("[sound:"))
            #expect(answer.html.contains(#"data-play="a:0""#))
            #expect(session.sound(forPlayButton: "a:0") == .file(adios))
        }
    }

    @Test("Several sounds and text to speech play in the order they appear; the answer side does not replay the question's")
    func orderOfSounds() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Listening")
            try await store.addNotes(ofType: "Basic", fields: [[
                "one [sound:one.mp3] two [sound:two.mp3] [anki:tts lang=ja_JP speed=1.5]三[/anki:tts]",
                "four [sound:four.mp3]",
            ]], toDeck: deck)
            let session = StudySessionModel(store: store, deckID: deck)
            await session.start()
            let media = store.location.mediaFolder

            let question = try #require(session.state.question).question
            #expect(session.soundsToAutoplay() == [
                .file(media.appendingPathComponent("one.mp3")),
                .file(media.appendingPathComponent("two.mp3")),
                .speech(.init(text: "三", language: "ja_JP", voices: [], speed: 1.5)),
            ])
            #expect(session.soundsToReplay() == session.soundsToAutoplay())
            // Each sound has its replay button where it was, in order.
            let buttons = question.html.matches(of: /data-play="([qa]:\d+)"/).map { String($0.output.1) }
            #expect(buttons == ["q:0", "q:1", "q:2"])
            #expect(question.html.firstRange(of: "one")!.lowerBound < question.html.firstRange(of: #"data-play="q:0""#)!.lowerBound)

            session.showAnswer()

            let four = CardSound.file(media.appendingPathComponent("four.mp3"))
            // {{FrontSide}} shows the question with its buttons, which play
            // the question's sounds, but only the answer's own sound plays
            // by itself.
            let answer = try #require(session.state.answer).answer
            let answerButtons = answer.html.matches(of: /data-play="([qa]:\d+)"/).map { String($0.output.1) }
            #expect(answerButtons == ["q:0", "q:1", "q:2", "a:0"])
            #expect(session.soundsToAutoplay() == [four])
            #expect(session.sound(forPlayButton: "q:1") == .file(media.appendingPathComponent("two.mp3")))
            #expect(session.sound(forPlayButton: "a:0") == four)
            #expect(session.sound(forPlayButton: "a:1") == nil)
            // Replaying the answer side plays the question's sounds first, as
            // Anki does by default.
            #expect(session.soundsToReplay().count == 4)
            #expect(session.soundsToReplay().last == four)
        }
    }

    @Test("The deck's options can stop audio playing by itself, and skip the question when replaying the answer")
    func deckAudioOptions() async throws {
        try await withTemporaryCollection { store in
            let deck = try await store.addDeck(named: "Quiet")
            try await store.addNotes(ofType: "Basic", fields: [["[sound:q.mp3]", "[sound:a.mp3]"]], toDeck: deck)
            try await store.setDeckOptions(of: deck, ["autoplay": false, "replayq": false])
            let session = StudySessionModel(store: store, deckID: deck)
            await session.start()
            let media = store.location.mediaFolder

            #expect(session.soundsToAutoplay().isEmpty)
            #expect(session.soundsToReplay() == [.file(media.appendingPathComponent("q.mp3"))])
            session.showAnswer()
            #expect(session.soundsToAutoplay().isEmpty)
            #expect(session.soundsToReplay() == [.file(media.appendingPathComponent("a.mp3"))])
        }
    }

    @Test("A phone call during a card's audio ends it, so auto-advance goes on and the answer's audio plays")
    func interruptedAudio() async throws {
        let output = SilentAudio()
        let audio = CardAudioPlayer(output: output)
        audio.play([.named("question.mp3"), .named("example.mp3")])
        var isOver = false
        Task {
            await audio.waitForCompletion()
            isOver = true
        }
        try await eventually("the question's audio playing") { output.played == [.named("question.mp3")] }

        output.interrupt()

        try await eventually("the audio over") { isOver }
        // The rest does not start during the call.
        #expect(output.played == [.named("question.mp3")])
        #expect(!output.isSessionActive)

        audio.play([.named("answer.mp3")], afterCurrent: true)
        try await eventually("the answer's audio playing") { output.played.last == .named("answer.mp3") }
        #expect(output.isSessionActive)
    }

    @Test("Replaying a sound while the audio session is still starting keeps the session for the new sound")
    func replayWhileTheSessionStarts() async throws {
        let output = SilentAudio()
        output.startsSlowly = true
        let audio = CardAudioPlayer(output: output)
        audio.play([.named("first.mp3")])
        try await eventually("the session starting") { output.starting.count == 1 }
        audio.play([.named("second.mp3")])
        try await eventually("the session starting again") { output.starting.count == 2 }

        output.finishStarting()

        try await eventually("the second sound playing") { output.played == [.named("second.mp3")] }
        #expect(output.isSessionActive)
        audio.stop()
        #expect(!output.isSessionActive)
    }
}

private extension CardSound {
    static func named(_ name: String) -> CardSound {
        .file(URL(filePath: "/media/\(name)"))
    }
}

/// Stands in for the device's audio: every sound plays until it is stopped
/// or interrupted.
@MainActor
private final class SilentAudio: CardAudioOutput {
    private(set) var played: [CardSound] = []
    private(set) var isSessionActive = false
    /// Whether the session starts only once the test calls `finishStarting()`.
    var startsSlowly = false
    private(set) var starting: [CheckedContinuation<Void, Never>] = []
    private var playing: CheckedContinuation<Bool, Never>?

    func activateSession() async -> Bool {
        if startsSlowly {
            await withCheckedContinuation { starting.append($0) }
        } else {
            isSessionActive = true
        }
        return true
    }

    /// Starts the session for every request, before the player hears of the
    /// first, as the device does on its own queue.
    func finishStarting() {
        isSessionActive = true
        starting.forEach { $0.resume() }
        starting = []
    }

    func releaseSession(waiting: Bool) {
        isSessionActive = false
    }

    func play(_ sound: CardSound) async -> Bool {
        played.append(sound)
        return await withCheckedContinuation { playing = $0 }
    }

    func stop() {
        end(completed: true)
    }

    /// Cuts the sound short, as a phone call does.
    func interrupt() {
        end(completed: false)
    }

    private func end(completed: Bool) {
        playing?.resume(returning: completed)
        playing = nil
    }
}

private extension CollectionStore {
    /// Changes options of the deck's preset, by their names in Anki's
    /// legacy deck options JSON.
    func setDeckOptions(of deckID: Int64, _ changes: [String: Any]) async throws {
        let deck = try await core.getDeck(.with { $0.did = deckID })
        let legacy = try await core.getDeckConfigLegacy(.with { $0.dcid = deck.normal.configID })
        var json = try #require(try JSONSerialization.jsonObject(with: legacy.json) as? [String: Any])
        json.merge(changes) { _, new in new }
        _ = try await core.addOrUpdateDeckConfigLegacy(.with { $0.json = try! JSONSerialization.data(withJSONObject: json) })
    }
}
