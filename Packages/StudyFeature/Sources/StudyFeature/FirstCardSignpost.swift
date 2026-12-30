import OSLog

/// Marks how long the learner waits for a deck's first card, from choosing the
/// deck until the card is drawn, for Instruments and StudyPerformanceUITests.
@MainActor
enum FirstCardSignpost {
    private static let signposter = OSSignposter(subsystem: "io.github.amemiya02.hayaki", category: "Study")
    private static var waiting: OSSignpostIntervalState?

    static func begin() {
        waiting = signposter.beginInterval("First Card", id: signposter.makeSignpostID())
    }

    static func end() {
        guard let waiting else { return }
        signposter.endInterval("First Card", waiting)
        Self.waiting = nil
    }
}
