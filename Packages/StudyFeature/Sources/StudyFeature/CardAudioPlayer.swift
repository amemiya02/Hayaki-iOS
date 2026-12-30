/// What `CardAudioPlayer` plays sounds with: `DeviceAudio`, or a stand-in in
/// tests.
@MainActor
protocol CardAudioOutput {
    /// Returns whether the audio session could be activated.
    func activateSession() async -> Bool
    func releaseSession(waiting: Bool)
    /// Plays one sound and returns when it has ended: false when the system
    /// cut it short, as a phone call, Siri or unplugged headphones do.
    func play(_ sound: CardSound) async -> Bool
    /// Ends the sound now playing early.
    func stop()
}

/// Plays a card's audio natively, one sound after another. Starting new
/// audio stops whatever was playing, as turning a card over or tapping a
/// replay button does in Anki.
@MainActor
final class CardAudioPlayer {
    private let output: any CardAudioOutput
    private var queue: Task<Void, Never>?
    private var pending: [CardSound] = []
    /// Whether this player activated the audio session and has not released it.
    private var holdsSession = false

    init(output: any CardAudioOutput) {
        self.output = output
    }

    /// Plays the sounds in order, optionally after sounds already queued for the question.
    ///
    /// Moving on to new sounds keeps the audio session active, so turning the
    /// card over or going to the next card while a sound plays does not wait
    /// for the session to be released.
    func play(_ sounds: [CardSound], afterCurrent: Bool = false) {
        if !afterCurrent { stopPlaying() }
        guard !sounds.isEmpty else {
            if queue == nil { releaseSession() }
            return
        }
        pending.append(contentsOf: sounds)
        guard queue == nil else { return }
        queue = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            await activateSession()
            while !pending.isEmpty, !Task.isCancelled {
                let completed = await output.play(pending.removeFirst())
                if !completed, !Task.isCancelled { pending.removeAll() }
            }
            guard !Task.isCancelled else { return }
            queue = nil
            releaseSession()
        }
    }

    func waitForCompletion() async {
        await queue?.value
    }

    /// Stops the audio and releases the audio session in the background.
    func stop() {
        stopPlaying()
        releaseSession()
    }

    /// Stops the audio and releases the audio session before returning, for
    /// a recorder or recognizer that sets up the session itself next.
    func stopAndReleaseSession() {
        stopPlaying()
        releaseSession(waiting: true)
    }

    private func stopPlaying() {
        queue?.cancel()
        queue = nil
        pending.removeAll()
        output.stop()
    }

    private func activateSession() async {
        guard !holdsSession else { return }
        if await output.activateSession() {
            holdsSession = true
            // Stopped meanwhile. Newer sounds, if any, go on with the session.
            if queue == nil {
                releaseSession()
            }
        }
    }

    private func releaseSession(waiting: Bool = false) {
        guard holdsSession else { return }
        holdsSession = false
        output.releaseSession(waiting: waiting)
    }
}

#if os(iOS)
import AVFoundation
import OSLog
import Synchronization

extension CardAudioPlayer {
    convenience init() {
        self.init(output: DeviceAudio())
    }
}

/// Plays files from the media folder with AVFoundation and text to speech
/// with the system's speech synthesizer.
@MainActor
private final class DeviceAudio: CardAudioOutput {
    private var player: AVPlayer?
    /// Ends the sound now playing early, when it is stopped.
    private var currentEnd: PlaybackEnd?
    private let synthesizer = AVSpeechSynthesizer()
    private let speechDelegate = SpeechDelegate()
    /// Where the audio session is activated and released, in order, off the
    /// main thread: releasing it right after stopping a sound blocks until
    /// the audio hardware has stopped, which takes more than half a second.
    nonisolated private static let sessionQueue = DispatchQueue(label: "io.github.amemiya02.hayaki.card-audio-session")

    init() {
        synthesizer.delegate = speechDelegate
    }

    func stop() {
        player?.pause()
        player = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        currentEnd?.signal()
        currentEnd = nil
    }

    func play(_ sound: CardSound) async -> Bool {
        let end = PlaybackEnd()
        currentEnd = end
        let interruptions = Self.observeInterruptions(of: end)
        let completed: Bool
        switch sound {
        case .file(let url):
            let item = AVPlayerItem(url: url)
            let player = AVPlayer(playerItem: item)
            self.player = player
            let center = NotificationCenter.default
            let observers = [AVPlayerItem.didPlayToEndTimeNotification, AVPlayerItem.failedToPlayToEndTimeNotification]
                .map { center.addObserver(forName: $0, object: item, queue: nil) { _ in end.signal() } }
            // A file that is missing or cannot be decoded is skipped.
            let status = item.observe(\.status, options: [.initial, .new]) { item, _ in
                if item.status == .failed {
                    Self.log.error("A card's sound could not be played: \(item.error?.localizedDescription ?? "", privacy: .public)")
                    end.signal()
                }
            }
            player.play()
            completed = await end.wait()
            observers.forEach(center.removeObserver)
            status.invalidate()
        case .speech(let speech):
            speechDelegate.current.withLock { $0 = end }
            synthesizer.speak(Self.utterance(speech))
            completed = await end.wait()
        }
        interruptions.forEach(NotificationCenter.default.removeObserver)
        // Newer audio may have replaced this sound already.
        if currentEnd === end {
            if !completed { stop() }
            currentEnd = nil
            player = nil
        }
        return completed
    }

    /// Ends the sound when the system takes the audio away. It only pauses
    /// the player then, and nothing else says that the sound will not go on.
    nonisolated private static func observeInterruptions(of end: PlaybackEnd) -> [any NSObjectProtocol] {
        let center = NotificationCenter.default
        return [
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) {
                let type = $0.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                if type == AVAudioSession.InterruptionType.began.rawValue { end.signal(completed: false) }
            },
            center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: nil) {
                let reason = $0.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                if reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { end.signal(completed: false) }
            },
        ]
    }

    private static func utterance(_ speech: CardSound.Speech) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: speech.text)
        utterance.voice = CardSpeechVoice.preferredVoice(for: speech)
        let speed = speech.speed > 0 ? speech.speed : 1
        utterance.rate = min(max(AVSpeechUtteranceDefaultSpeechRate * speed, AVSpeechUtteranceMinimumSpeechRate),
                             AVSpeechUtteranceMaximumSpeechRate)
        return utterance
    }

    /// Card audio plays even with the ring/silent switch on silent, as the
    /// learner asked for it by studying, and lowers other apps' audio while
    /// it plays. Runs off the main actor so audio hardware startup never stalls UI.
    func activateSession() async -> Bool {
        await withCheckedContinuation { continuation in
            Self.sessionQueue.async {
                do {
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
                    try session.setActive(true)
                    continuation.resume(returning: true)
                } catch {
                    Self.log.error("The audio session could not start: \(error, privacy: .public)")
                    continuation.resume(returning: false)
                }
            }
        }
    }

    func releaseSession(waiting: Bool) {
        let release: @Sendable () -> Void = {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        if waiting {
            Self.sessionQueue.sync(execute: release)
        } else {
            Self.sessionQueue.async(execute: release)
        }
    }

    nonisolated private static let log = Logger(subsystem: "io.github.amemiya02.hayaki", category: "CardAudioPlayer")
}

/// The end of one sound: signalled once, by whichever comes first of the
/// sound ending, failing, being stopped or being interrupted.
private final class PlaybackEnd: Sendable {
    private struct State {
        /// Nil until the end, then false when the sound was interrupted.
        var completed: Bool?
        var waiter: CheckedContinuation<Bool, Never>?
    }

    private let state = Mutex(State())

    func signal(completed: Bool = true) {
        let waiter = state.withLock { state -> CheckedContinuation<Bool, Never>? in
            guard state.completed == nil else { return nil }
            state.completed = completed
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resume(returning: completed)
    }

    func wait() async -> Bool {
        await withCheckedContinuation { continuation in
            let completed = state.withLock { state in
                if state.completed == nil { state.waiter = continuation }
                return state.completed
            }
            if let completed { continuation.resume(returning: completed) }
        }
    }
}

private final class SpeechDelegate: NSObject, AVSpeechSynthesizerDelegate, Sendable {
    let current = Mutex<PlaybackEnd?>(nil)

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        current.withLock { $0?.signal() }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        current.withLock { $0?.signal() }
    }
}
#endif
