import AnkiCore
import AnkiProto
import CollectionStore
import Foundation
import Observation

/// What a study session has come to when nothing is left to study.
public struct SessionSummary: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        case dailyLimit
        case learningLater
        case buried
        case done
    }

    public var reason: Reason {
        if dailyLimitReached { return .dailyLimit }
        if nextLearningAt != nil { return .learningLater }
        if hasBuried { return .buried }
        return .done
    }

    public let dailyLimitReached: Bool
    public let nextLearningAt: Date?
    public let hasBuried: Bool
    public let nextDayStartsAt: Date
    public let isFiltered: Bool

    /// Reviews made in this session.
    public let reviewed: Int
    /// How many of this session's reviews got each rating.
    public let ratings: RatingBreakdown
    /// The answer time the core recorded for this session's reviews, as
    /// Anki counts studying time.
    public let timeSpent: Duration
    /// The core's own description of today's studying in this collection,
    /// such as "Studied 12 cards in 3.5 minutes today (17.5s/card)", in the
    /// core's language.
    public let studiedToday: String
    /// Learning cards of the deck that come due later today, beyond Anki's
    /// learn-ahead limit.
    public let learningLaterToday: Int
    /// The hour the next study day starts, from the collection's preferences.
    public let rolloverHour: Int
    /// Cards of the deck buried until the next day, for Unbury.
    public let buriedCount: Int
    /// The deck's daily limit, when the deck finished on it with more cards.
    public let dailyLimit: DailyLimitReached?
    /// The deck's description as plain text, or empty.
    public let deckDescription: String
}

/// How many reviews got each rating.
public struct RatingBreakdown: Equatable, Sendable {
    private var counts: [Rating: Int] = [:]

    public init() {}

    public subscript(rating: Rating) -> Int {
        get { counts[rating, default: 0] }
        set { counts[rating] = newValue }
    }

    public var total: Int { counts.values.reduce(0, +) }
}

/// One review answered in this session, kept so undo and redo can take it
/// out of the session's summary and put it back.
private struct SessionReview {
    let rating: Rating
    let taken: Duration
}

/// A study session over one deck: the learner sees each card's question,
/// reveals the answer and rates the review, until nothing is left for today.
///
/// The cards, their order, the counts and the intervals all come from the
/// core's queue for the deck (and its child decks); every answer goes to the
/// core through `CollectionStore.modify(_:)`, so the deck list and other
/// screens see the change.
@MainActor
@Observable
public final class StudySessionModel {
    public enum State: Equatable {
        case loading
        /// The card's question side is shown.
        case question(StudyCard)
        /// The card's answer side is shown, with the rating buttons.
        case answer(StudyCard)
        /// Nothing is left to study in the deck today.
        case finished(SessionSummary)
        case failed(message: String)

        public var question: StudyCard? {
            if case .question(let card) = self { card } else { nil }
        }

        public var answer: StudyCard? {
            if case .answer(let card) = self { card } else { nil }
        }

        public var finished: SessionSummary? {
            if case .finished(let summary) = self { summary } else { nil }
        }

        /// The card shown, whichever side.
        public var card: StudyCard? {
            question ?? answer
        }
    }

    /// Which queue the current card came from, to highlight its counter in the
    /// study bar.
    public enum ActiveQueue: Equatable, Sendable {
        case new, learning, due
    }

    public private(set) var state: State = .loading
    /// The new, learning and due cards left in the deck today.
    public private(set) var counts = StudyCounts(new: 0, learning: 0, due: 0)
    /// The queue of the card currently on screen, or nil when finished.
    public private(set) var activeQueue: ActiveQueue?
    /// Whether the session has anything to show progress through.
    public var hasStudyProgress: Bool { reviewedCount + counts.total > 0 }
    /// The session's progress: the reviews made so far over those plus the
    /// cards left today.
    public var progress: Double {
        let total = reviewedCount + counts.total
        guard total > 0 else { return 0 }
        return Double(reviewedCount) / Double(total)
    }
    /// The averages the remaining time is estimated from, read once a
    /// session, after its first card is shown.
    private var estimate: StudyEstimate?
    /// About how many minutes the cards left today will take; nil until the
    /// averages are read.
    public var remainingMinutes: Int? { estimate?.remainingMinutes(for: counts) }
    /// The study bar's counts with their words, the current queue and the
    /// remaining time.
    var barCounts: StudyBarCounts {
        StudyBarCounts(
            counts: counts, current: activeQueue,
            minutes: (estimate ?? StudyEstimate()).remainingMinutes(for: counts)
        )
    }

    public enum LeechFeedback: Equatable, Sendable {
        case tagged
        case suspended
    }

    public private(set) var leechFeedback: LeechFeedback?
    /// Whether the core refused the last rating because the card is no longer
    /// as it was shown: a new day has begun, or it was reviewed elsewhere. The
    /// queue has then been read again. Any other refusal ends the session.
    public private(set) var ratingWasRefused = false
    /// The last review answered in this session, for the study bar's Undo
    /// chip, while undoing would revert it: nil once it is undone or once
    /// another undoable step, such as a flag or a bury, comes after it.
    public private(set) var lastAnswer: AnsweredReview?
    /// The core's undo step for `lastAnswer`.
    @ObservationIgnored private var lastAnswerStep: UInt32?

    /// The side the card's web view last finished drawing, as the study
    /// screen reports it with `sideDidRender(_:)`.
    private var renderedSide: ShownSide?

    /// The side of the card on screen now, or nil when no card is shown.
    public var shownSide: ShownSide? {
        state.card.map { ShownSide(cardID: $0.id, isAnswer: state.answer != nil, presentation: presentationNumber) }
    }

    /// Whether the side on screen has finished drawing.
    public var isShownSideRendered: Bool {
        shownSide != nil && renderedSide == shownSide
    }

    /// Whether the answer can be revealed: a question is shown and has
    /// finished drawing, so the learner never rates a card whose question
    /// they did not see.
    public var canShowAnswer: Bool {
        state.question != nil && isShownSideRendered && !isBusy
    }

    /// Records that the card's web view finished drawing `side`. A report
    /// for a side no longer shown is ignored.
    public func sideDidRender(_ side: ShownSide) {
        guard side == shownSide else { return }
        renderedSide = side
    }

    /// Reviews made in this session so far.
    public private(set) var reviewedCount = 0
    public private(set) var previousCardID: Int64?
    public private(set) var presentationNumber = 0
    public private(set) var showsRemainingCounts = true
    public private(set) var showsRatingIntervals = true
    public private(set) var hidesAudioButtons = false
    public private(set) var interruptsAudioWhenAnswering = false
    public private(set) var currentDeckName = ""
    public private(set) var showsAnswerTimer = false
    public private(set) var timeboxLimit: Duration = .zero
    @ObservationIgnored private var timeboxBeganAt = ContinuousClock.now
    @ObservationIgnored private var timeboxReviewed = 0
    @ObservationIgnored private var revealedAt: ContinuousClock.Instant?
    private var activeOptions: CardOptions?
    /// Whether an answer is being sent to the core, so another one is not.
    public private(set) var isAnswering = false
    public private(set) var isPerformingAction = false
    public var isBusy: Bool { isAnswering || isPerformingAction || customSchedulingRequest != nil }
    private(set) var customSchedulingRequest: CustomSchedulingRequest?
    @ObservationIgnored private var customSchedulingSource = ""

    public private(set) var canUndo = false
    public private(set) var canRedo = false
    public private(set) var actionError: String?
    /// The core's name for the undo step of choosing a deck to study.
    @ObservationIgnored private var deckSelectionStep: String?

    /// The next deck with cards left today, in the deck list's order, for
    /// Continue on the finished screen; nil until it is found, and when every
    /// other deck is done.
    public private(set) var nextDeck: NextStudyDeck?
    @ObservationIgnored private(set) var nextDeckLookup: Task<Void, Never>?

    // The core assigns a new counter whenever it applies, undoes or redoes
    // a step. Keep only review counters from this session in these sets.
    @ObservationIgnored private var appliedReviews: [UInt32: SessionReview] = [:]
    @ObservationIgnored private var revertedReviews: [UInt32: SessionReview] = [:]
    @ObservationIgnored private var sessionRatings = RatingBreakdown()
    @ObservationIgnored private var sessionTime: Duration = .zero

    @ObservationIgnored let store: CollectionStore
    public let deckID: Int64
    /// When the current card's question was shown, for the time the review
    /// took.
    @ObservationIgnored private var questionShownAt = ContinuousClock.now
    /// The options of each card's home deck, by deck id.
    @ObservationIgnored private var cardOptions: [Int64: CardOptions] = [:]
    /// What the learner typed on the shown card, for its answer side.
    @ObservationIgnored private var typedAnswer = ""
    /// The audio options of the shown card's home deck.
    @ObservationIgnored private var audioOptions = AudioOptions()

    @ObservationIgnored private var prefetched: (id: Int64, states: Anki_Scheduler_SchedulingStates, card: StudyCard, options: CardOptions)?
    @ObservationIgnored private var prefetchTask: Task<Void, Never>?
    /// Whether a card read ahead has maths, so the card page can load MathJax
    /// while the learner is still on the card before.
    private(set) var expectsMaths = false
    /// The scheduler day the queue was last read on, as the core counts days.
    @ObservationIgnored private var studyDay: UInt32?

    public init(store: CollectionStore, deckID: Int64) {
        self.store = store
        self.deckID = deckID
    }

    /// Makes the deck the one being studied and shows its first card, or the
    /// finished state when it has nothing left today.
    public func start() async {
        do {
            // The core's queue is the current deck's.
            try await store.modify(.setCurrentDeck(.with { $0.did = deckID }))
        } catch {
            state = .failed(message: error.message)
            return
        }
        deckSelectionStep = await store.core.deckSelectionStepName()
        await refreshReviewerPreferences()
        studyDay = try? await store.core.schedTimingToday().daysElapsed
        restartTimebox()
        await showNextCard()
        // Only the minutes left need it, so the first card does not wait.
        estimate = await StudyEstimate.load(from: store)
    }

    /// Starts the session, then keeps the shown card current until the
    /// calling task is cancelled: when its note or note type is edited (for
    /// example from the study screen), the same card and side are drawn
    /// again with the new content; after a sync, the queue is read again. The
    /// study screen runs this in its `.task`.
    public func run() async {
        // Subscribed before starting, so no change in between is missed.
        let changes = store.changes()
        defer { nextDeckLookup?.cancel() }
        if case .loading = state {
            await start()
        }
        for await change in changes where !change.isDisjoint(with: [.note, .noteText, .notetype]) {
            if change == .everything {
                // The card may have been reviewed on another device, and the
                // core refuses an answer from its old scheduling states.
                await finishCurrentAction()
                await refreshAfterExternalChanges()
                continue
            }
            // Reviewer actions refresh after applying their own changes.
            guard !isPerformingAction else { continue }
            await redrawShownCard()
            await refreshUndoStatus()
        }
    }

    /// Returns once no answer or action is under way.
    private func finishCurrentAction() async {
        for await _ in Observations({ self.isBusy }) where !isBusy { return }
    }

    private func invalidatePrefetch() {
        prefetchTask?.cancel()
        prefetchTask = nil
        prefetched = nil
    }

    private func redrawShownCard() async {
        invalidatePrefetch()
        guard let card = state.card else { return }
        do {
            let redrawn = try await card.redrawn(core: store.core)
            let redrawnAnswer = try await redrawn.answering(typed: typedAnswer, core: store.core)
            // The learner may have moved on meanwhile.
            switch state {
            case .question(let shown) where shown.id == card.id: state = .question(redrawn)
            case .answer(let shown) where shown.id == card.id: state = .answer(redrawnAnswer)
            default: break
            }
        } catch where error.kind == .notFoundError {
            await showNextCard()
        } catch {
            state = .failed(message: error.message)
        }
    }

    /// Shows the question side of the card the core puts next in the queue,
    /// or the finished state when there is none. Call it after anything that
    /// changes the queue, such as undoing, burying or suspending.
    public func showNextCard() async {
        await loadQueue(keepingVisibleSide: false)
    }

    func refreshAfterExternalChanges() async {
        guard store.allowsNewProfileWork else { return }
        invalidatePrefetch()
        await runAction { () async throws(CoreError) in
            guard await returnToDeck() else { return }
            cardOptions.removeAll()
            await refreshReviewerPreferences()
            studyDay = try? await store.core.schedTimingToday().daysElapsed
            await loadQueue(keepingVisibleSide: true)
            // On a new day, reading the queue ends what could be undone.
            await refreshUndoStatus()
        }
    }

    /// Reads the queue again when a new day has begun since it was read, as
    /// when the learner comes back to the session the next morning: the core
    /// refuses an answer from the day before's scheduling states, and a
    /// finished deck may have cards again.
    func refreshIfDayChanged() async {
        await finishCurrentAction()
        guard let studyDay, let today = try? await store.core.schedTimingToday().daysElapsed,
              today != studyDay else { return }
        await refreshAfterExternalChanges()
    }

    /// Makes this session's deck the core's current one again when something
    /// else, such as undoing a step, changed it: the queue is always the
    /// current deck's. Returns false, showing why, when that cannot be done.
    private func returnToDeck() async -> Bool {
        do {
            guard try await store.core.getCurrentDeck().id != deckID else { return true }
            // The core would accept the id of a deck that is gone.
            _ = try await store.core.getDeck(.with { $0.did = deckID })
            try await store.modify(.setCurrentDeck(.with { $0.did = deckID }))
            return true
        } catch {
            // Redo can bring the deck back.
            await refreshUndoStatus()
            state = .failed(message: error.kind == .notFoundError
                ? String(localized: "This Deck no longer exists.", bundle: .module, comment: "Study screen, under \"Could Not Continue Studying\": undoing a step removed the deck being studied.")
                : error.message)
            return false
        }
    }

    private func loadQueue(keepingVisibleSide: Bool, undoStatus: Anki_Collection_UndoStatus? = nil) async {
        customSchedulingRequest = nil
        if let undoStatus {
            applyUndoStatus(undoStatus)
        } else {
            await refreshUndoStatus()
        }
        do {
            let queued = try await store.core.getQueuedCards(.with { $0.fetchLimit = 2 })
            counts = StudyCounts(queued)
            activeQueue = queued.cards.first.flatMap { card in
                switch card.queue {
                case .new: .new
                case .learning: .learning
                case .review: .due
                case .UNRECOGNIZED: nil
                }
            }
            if let next = queued.cards.first {
                nextDeckLookup?.cancel()
                nextDeckLookup = nil
                nextDeck = nil
                let card: StudyCard
                let settings: CardOptions
                if let cached = prefetched, cached.id == next.card.id, cached.states == next.states {
                    card = cached.card
                    settings = cached.options
                    prefetched = nil
                } else {
                    invalidatePrefetch()
                    card = try await StudyCard.render(next, core: store.core)
                    settings = try await options(for: card)
                }
                if queued.cards.count > 1 {
                    let upcoming = queued.cards[1]
                    if prefetched?.id != upcoming.card.id || prefetched?.states != upcoming.states {
                        schedulePrefetch(upcoming)
                    }
                } else {
                    invalidatePrefetch()
                }
                activeOptions = settings
                audioOptions = settings.audio
                showsAnswerTimer = settings.showsAnswerTimer
                currentDeckName = settings.deckName
                if !customSchedulingSource.isEmpty {
                    customSchedulingRequest = try? CustomSchedulingRequest(program: customSchedulingSource, queued: next)
                }
                if keepingVisibleSide, state.card?.id == card.id {
                    if state.answer != nil {
                        state = .answer(try await card.answering(typed: typedAnswer, core: store.core))
                    } else {
                        state = .question(card)
                    }
                    return
                }
                questionShownAt = .now
                revealedAt = nil
                presentationNumber += 1
                state = .question(card)
            } else {
                invalidatePrefetch()
                lookUpNextDeck()
                state = .finished(try await summary())
            }
        } catch {
            state = .failed(message: error.message)
        }
    }

    private func schedulePrefetch(_ upcoming: Anki_Scheduler_QueuedCards.QueuedCard) {
        prefetchTask?.cancel()
        let core = store.core
        prefetchTask = Task { [weak self] in
            guard let card = try? await StudyCard.render(upcoming, core: core),
                  !Task.isCancelled, let self,
                  let settings = try? await self.options(for: card),
                  !Task.isCancelled else { return }
            self.prefetched = (upcoming.card.id, upcoming.states, card, settings)
            if card.hasMaths { self.expectsMaths = true }
        }
    }

    public func browseDestination() async throws(CoreError) -> ReviewerDestination? {
        guard let card = state.card else { return nil }
        let deck = try await store.core.getDeck(.with { $0.did = card.deckID })
        let search = try await store.core.buildSearchString(.with {
            $0.deck = deck.name.replacingOccurrences(of: "\u{1F}", with: "::")
        }).val
        guard state.card?.id == card.id else { return nil }
        return .browse(search: search, cardID: card.id)
    }

    func applyCustomSchedule(requestID: UUID, json: String?) async {
        guard let request = customSchedulingRequest, request.id == requestID,
              let card = state.card, card.id == request.cardID else { return }
        do {
            guard let json else { throw CocoaError(.coderInvalidValue) }
            var updated = try Anki_Scheduler_SchedulingStates(jsonString: json)
            guard [updated.again, updated.hard, updated.good, updated.easy].allSatisfy({ $0.kind != nil }) else {
                throw CocoaError(.coderInvalidValue)
            }
            updated.current = card.states.current
            let revised = try await card.applyingSchedule(updated, core: store.core)
            guard customSchedulingRequest?.id == requestID, state.card?.id == card.id else { return }
            state = state.answer == nil ? .question(revised) : .answer(revised)
        } catch {
            guard customSchedulingRequest?.id == requestID else { return }
            actionError = String(localized: "Custom scheduling could not run. Standard intervals were kept.", bundle: .module)
        }
        if customSchedulingRequest?.id == requestID { customSchedulingRequest = nil }
    }

    /// Turns the card over to its answer side. On a card that asks the
    /// learner to type the answer, the answer side shows the expected answer,
    /// as when nothing was typed.
    public func showAnswer() {
        guard case .question(let card) = state, !isBusy else { return }
        typedAnswer = ""
        revealedAt = .now
        state = .answer(card)
    }

    /// Turns the card over to its answer side, which on a card that asks the
    /// learner to type the answer shows the core's comparison of `typed`
    /// with the expected answer. Other cards ignore `typed`.
    public func showAnswer(typed: String) async {
        guard case .question(let card) = state, !isBusy else { return }
        guard card.asksForTypedAnswer else {
            showAnswer()
            return
        }
        isPerformingAction = true
        defer { isPerformingAction = false }
        do {
            let answered = try await card.answering(typed: typed, core: store.core)
            // The learner may have moved on meanwhile.
            guard case .question(let shown) = state, shown.id == card.id else { return }
            typedAnswer = typed
            revealedAt = .now
            state = .answer(answered)
        } catch {
            state = .failed(message: error.message)
        }
    }

    /// Rates the review of the card whose answer is shown, sends it to the
    /// core, and moves on to the next card.
    public func answer(_ rating: Rating) async {
        guard case .answer(let card) = state, !isBusy else { return }
        isAnswering = true
        ratingWasRefused = false
        leechFeedback = nil
        lastAnswer = nil
        lastAnswerStep = nil
        do {
            let taken = min(ContinuousClock.now - questionShownAt, try await answerTimeCap(for: card))
            let millisecondsTaken = UInt32(taken.components.seconds * 1000
                + taken.components.attoseconds / 1_000_000_000_000_000)
            let newState: Anki_Scheduler_SchedulingState = switch rating {
            case .again: card.states.again
            case .hard: card.states.hard
            case .good: card.states.good
            case .easy: card.states.easy
            }
            try await store.modify(.answerCard(.with {
                $0.cardID = card.id
                $0.currentState = card.states.current
                $0.newState = newState
                $0.rating = rating.proto
                $0.answeredAtMillis = Int64(Date().timeIntervalSince1970 * 1000)
                $0.millisecondsTaken = millisecondsTaken
            }))
            let review = SessionReview(rating: rating, taken: .milliseconds(millisecondsTaken))
            reviewedCount += 1
            count(review, sign: 1)
            previousCardID = card.id
            let answered = AnsweredReview(number: reviewedCount, rating: rating, interval: card.intervals[rating])
            var undoStatus: Anki_Collection_UndoStatus?
            if rating == .again, (try? await store.core.stateIsLeech(newState).val) == true {
                let updated = try? await store.core.getCard(.with { $0.cid = card.id })
                leechFeedback = updated?.queue == -1 ? .suspended : .tagged
            }
            if let status = try? await store.core.getUndoStatus() {
                undoStatus = status
                if !status.undo.isEmpty {
                    appliedReviews[status.lastStep] = review
                    lastAnswer = answered
                    lastAnswerStep = status.lastStep
                }
            }
            revertedReviews.removeAll()
            await loadQueue(keepingVisibleSide: false, undoStatus: undoStatus)
            // Only VoiceOver needs the interval in words, so the next card
            // does not wait for them.
            isAnswering = false
            let spoken = await spokenInterval(of: newState)
            if lastAnswer == answered { lastAnswer?.spokenInterval = spoken }
        } catch where error.refusesOutdatedCard {
            isAnswering = false
            await refreshAfterExternalChanges()
            ratingWasRefused = true
        } catch {
            isAnswering = false
            state = .failed(message: error.message)
        }
    }

    /// Runs a command that acts on the study session or changes the collection.
    /// Presentation commands are handled by the reviewer after this returns false.
    @discardableResult
    public func perform(_ command: ReviewerCommand, typed: String = "") async -> Bool {
        guard !isBusy else { return false }
        if let rating = command.rating {
            guard state.answer != nil else { return false }
            await answer(rating)
            return true
        }
        if let flag = command.flag {
            guard let card = state.card else { return false }
            await setFlag(command.togglesFlag && card.flag == flag ? 0 : flag)
            return true
        }
        switch command {
        case .undo:
            guard canUndo else { return false }
            await undo()
        case .redo:
            guard canRedo else { return false }
            await redo()
        case .showAnswer:
            guard canShowAnswer else { return false }
            await showAnswer(typed: typed)
        case .mark, .buryCard, .buryNote, .suspendCard, .suspendNote:
            guard state.card != nil else { return false }
            switch command {
            case .mark: await toggleMark()
            case .buryCard, .buryNote: await bury(note: command == .buryNote)
            case .suspendCard, .suspendNote: await suspend(note: command == .suspendNote)
            default: break
            }
        default:
            return false
        }
        return true
    }

    public func undo() async {
        guard canUndo else { return }
        invalidatePrefetch()
        await runAction { () async throws(CoreError) in
            let result = try await store.modify(.undo())
            if let review = appliedReviews.removeValue(forKey: result.counter) {
                reviewedCount -= 1
                count(review, sign: -1)
                revertedReviews[result.newStatus.lastStep] = review
                lastAnswer = nil
                lastAnswerStep = nil
                leechFeedback = nil
            }
            guard await returnToDeck() else { return }
            await showNextCard()
        }
    }

    public func redo() async {
        guard canRedo else { return }
        invalidatePrefetch()
        await runAction { () async throws(CoreError) in
            let result = try await store.modify(.redo())
            if let review = revertedReviews.removeValue(forKey: result.counter) {
                reviewedCount += 1
                count(review, sign: 1)
                appliedReviews[result.newStatus.lastStep] = review
            }
            guard await returnToDeck() else { return }
            await showNextCard()
        }
    }

    /// How long until the card comes back after `state`, spelt out in the
    /// core's language ("3 days"), or empty when the core cannot say.
    private func spokenInterval(of state: Anki_Scheduler_SchedulingState) async -> String {
        guard let seconds = state.intervalSeconds,
              let text = try? await store.core.formatTimespan(.with {
                  $0.seconds = Float(seconds)
                  $0.context = .intervals
              }) else { return "" }
        return text.val.withoutIsolationMarks
    }

    private func count(_ review: SessionReview, sign: Int) {
        sessionRatings[review.rating] += sign
        sessionTime += review.taken * sign
    }

    public func bury(note: Bool) async {
        await skip(note: note, mode: .buryUser)
    }

    public func suspend(note: Bool) async {
        await skip(note: note, mode: .suspend)
    }

    private func skip(note: Bool, mode: Anki_Scheduler_BuryOrSuspendCardsRequest.Mode) async {
        guard let card = state.card else { return }
        await runAction { () async throws(CoreError) in
            try await store.modify(.buryOrSuspendCards(.with {
                if note { $0.noteIds = [card.noteID] } else { $0.cardIds = [card.id] }
                $0.mode = mode
            }))
            await showNextCard()
        }
    }

    public func unburyDeck() async {
        guard state.finished?.hasBuried == true else { return }
        await runAction { () async throws(CoreError) in
            try await store.modify(.unburyDeck(.with { $0.deckID = deckID }))
            await showNextCard()
        }
    }

    public func rebuildFinishedFilteredDeck() async {
        guard state.finished?.isFiltered == true else { return }
        await runAction { () async throws(CoreError) in
            try await store.modify(.rebuildFilteredDeck(.with { $0.did = deckID }))
            await showNextCard()
        }
    }

    /// Empties the finished filtered deck, returning its cards to their
    /// home decks.
    public func emptyFinishedFilteredDeck() async {
        guard state.finished?.isFiltered == true else { return }
        await runAction { () async throws(CoreError) in
            try await store.modify(.emptyFilteredDeck(.with { $0.did = deckID }))
            await showNextCard()
        }
    }

    public func setFlag(_ flag: UInt32) async {
        guard let card = state.card, flag < 8 else { return }
        await runAction { () async throws(CoreError) in
            try await store.modify(.setFlag(.with {
                $0.cardIds = [card.id]
                $0.flag = flag
            }))
            await redrawShownCard()
            await refreshUndoStatus()
        }
    }

    public var isCurrentNoteMarked: Bool { state.card?.isNoteMarked == true }

    public func toggleMark() async {
        guard let card = state.card else { return }
        await runAction { () async throws(CoreError) in
            try await store.toggleNoteMark(card.noteID)
            await redrawShownCard()
            await refreshUndoStatus()
        }
    }

    func tags(of noteID: Int64) async throws(CoreError) -> [String] {
        try await store.core.getNote(.with { $0.nid = noteID }).tags
    }

    func setTags(_ tags: [String], on noteID: Int64) async throws(CoreError) {
        var note = try await store.core.getNote(.with { $0.nid = noteID })
        guard note.tags != tags else { return }
        note.tags = tags
        let updated = note
        try await store.modify(.updateNotes(.with { $0.notes = [updated] }))
        await refreshUndoStatus()
    }

    func updateTemplateTags(noteID: Int64, update: (inout [String]) -> Void) async {
        await runAction { () async throws(CoreError) in
            var updated = try await tags(of: noteID)
            update(&updated)
            try await setTags(updated, on: noteID)
            await redrawShownCard()
        }
    }

    public func setDueDate(_ days: String) async {
        guard let card = state.card else { return }
        await runAction { () async throws(CoreError) in
            try await store.modify(.setDueDate(.with {
                $0.cardIds = [card.id]
                $0.days = days
            }))
            await showNextCard()
        }
    }

    public func resetProgress() async {
        guard let card = state.card else { return }
        await runAction { () async throws(CoreError) in
            let defaults = try await store.core.scheduleCardsAsNewDefaults(.with { $0.context = .reviewer })
            try await store.modify(.scheduleCardsAsNew(.with {
                $0.cardIds = [card.id]
                $0.log = true
                $0.restorePosition = defaults.restorePosition
                $0.resetCounts = defaults.resetCounts
                $0.context = .reviewer
            }))
            await showNextCard()
        }
    }

    public func deleteNote() async {
        guard let card = state.card else { return }
        await runAction { () async throws(CoreError) in
            try await store.modify(.removeNotes(.with { $0.cardIds = [card.id] }))
            await showNextCard()
        }
    }

    public func clearActionError() {
        actionError = nil
    }

    private func runAction(_ action: () async throws(CoreError) -> Void) async {
        guard !isBusy else { return }
        isPerformingAction = true
        defer { isPerformingAction = false }
        do {
            try await action()
        } catch {
            actionError = error.message
        }
    }

    private func refreshUndoStatus() async {
        applyUndoStatus(try? await store.core.getUndoStatus())
    }

    private func applyUndoStatus(_ status: Anki_Collection_UndoStatus?) {
        // Choosing the deck to study is an undo step too. Undoing it would
        // show another deck's cards, so it is never offered.
        func isOffered(_ step: String?) -> Bool {
            step?.isEmpty == false && step != deckSelectionStep
        }
        canUndo = isOffered(status?.undo)
        canRedo = isOffered(status?.redo)
        if status?.redo.isEmpty != false { revertedReviews.removeAll() }
        // Undo would now revert something other than the last answer.
        if let step = lastAnswerStep, status?.undo.isEmpty != false || status?.lastStep != step {
            lastAnswer = nil
            lastAnswerStep = nil
        }
    }

    private func summary() async throws(CoreError) -> SessionSummary {
        let congrats = try await store.core.congratsInfo()
        let timing = try await store.core.schedTimingToday()
        let learningDelay = congrats.secsUntilNextLearn
        let nextLearningAt = congrats.learnRemaining > 0 && learningDelay < 86_400
            ? Date.now.addingTimeInterval(Double(learningDelay))
            : nil
        let hasBuried = congrats.haveSchedBuried || congrats.haveUserBuried
        let rollover = (try? await store.core.getPreferences().scheduling.rollover) ?? 4
        return SessionSummary(
            dailyLimitReached: congrats.newRemaining || congrats.reviewRemaining,
            nextLearningAt: nextLearningAt,
            hasBuried: hasBuried,
            nextDayStartsAt: Date(timeIntervalSince1970: Double(timing.nextDayAt)),
            isFiltered: congrats.isFilteredDeck,
            reviewed: reviewedCount,
            ratings: sessionRatings,
            timeSpent: sessionTime,
            studiedToday: try await store.core.studiedToday().val.withoutIsolationMarks,
            learningLaterToday: Int(congrats.learnRemaining),
            rolloverHour: Int(rollover),
            buriedCount: hasBuried ? await buriedCount() : 0,
            dailyLimit: await reachedLimit(congrats, today: timing.daysElapsed),
            deckDescription: FinishedText.plainText(fromHTML: congrats.deckDescription)
        )
    }

    /// Finds the next deck for Continue in the deck tree the Decks screen
    /// shows. The finished screen does not wait for it: while RWKV scheduling
    /// prepares, the tree's counts can take minutes.
    private func lookUpNextDeck() {
        nextDeckLookup?.cancel()
        nextDeckLookup = Task { [weak self, store, deckID] in
            do {
                let root = try await store.dueDeckTree()
                guard !Task.isCancelled else { return }
                self?.nextDeck = NextStudyDeck.after(deckID, in: root.children.map(DeckListEntry.init))
            } catch {
                // Without Continue the screen would read as if every other
                // deck were done.
                guard !Task.isCancelled else { return }
                self?.actionError = error.localizedDescription
            }
        }
    }

    /// The deck's cards (with its children's) buried until the next day.
    private func buriedCount() async -> Int {
        guard let deck = try? await store.core.getDeck(.with { $0.did = deckID }),
              let search = try? await store.core.buildSearchString(.with {
                  $0.deck = deck.name.replacingOccurrences(of: "\u{1F}", with: "::")
              }).val,
              let found = try? await store.core.searchCards(.with { $0.search = "\(search) is:buried" })
        else { return 0 }
        return found.ids.count
    }

    /// The daily limit that keeps cards of the deck waiting, with how many
    /// cards it studied today count toward it; nil when no limit of its own
    /// is reached, such as when a child deck's is.
    private func reachedLimit(_ congrats: Anki_Scheduler_CongratsInfoResponse, today: UInt32) async -> DailyLimitReached? {
        guard congrats.newRemaining || congrats.reviewRemaining,
              let deck = try? await store.core.getDeck(.with { $0.did = deckID }),
              case .normal(let normal)? = deck.kind,
              let config = try? await store.core.getDeckConfig(.with { $0.dcid = normal.configID }).config,
              let studied = try? await store.core.countsForDeckToday(.with { $0.did = deckID })
        else { return nil }
        // The deck's own limits for today, as the core picks them: today's
        // override, then the deck's own limit, then its preset's.
        let newLimit = normal.hasNewLimitToday && normal.newLimitToday.today == today
            ? normal.newLimitToday.limit
            : normal.hasNewLimit ? normal.newLimit : config.newPerDay
        if congrats.newRemaining, studied.new >= newLimit {
            return DailyLimitReached(kind: .new, studied: Int(studied.new), limit: Int(newLimit))
        }
        let reviewLimit = normal.hasReviewLimitToday && normal.reviewLimitToday.today == today
            ? normal.reviewLimitToday.limit
            : normal.hasReviewLimit ? normal.reviewLimit : config.reviewsPerDay
        // New cards count toward the review limit, and wait behind it, unless
        // the collection has them ignore it.
        let options = try? await store.core.getDeckConfigsForUpdate(.with { $0.did = deckID })
        let includesNew = options?.newCardsIgnoreReviewLimit != true
        let reviewed = Int(studied.review) + (includesNew ? Int(studied.new) : 0)
        guard congrats.reviewRemaining || includesNew, reviewed >= reviewLimit else { return nil }
        return DailyLimitReached(kind: .review, studied: reviewed, limit: Int(reviewLimit))
    }

    public func refreshReviewerPreferences() async {
        customSchedulingSource = (try? await store.core.getConfigString(.with {
            $0.key = .cardStateCustomizer
        }).val.trimmingCharacters(in: .whitespacesAndNewlines)) ?? ""
        guard let config = try? await store.core.getPreferences().reviewing else { return }
        showsRemainingCounts = config.showRemainingDueCounts
        showsRatingIntervals = config.showIntervalsOnButtons
        hidesAudioButtons = config.hideAudioPlayButtons
        interruptsAudioWhenAnswering = config.interruptAudioWhenAnswering
        timeboxLimit = .seconds(config.timeLimitSecs)
    }

    public var autoAdvancePlan: AutoAdvancePlan? {
        guard let options = activeOptions, state.card != nil else { return nil }
        let showingAnswer = state.answer != nil
        let delay = showingAnswer ? options.answerDelay : options.questionDelay
        guard delay > .zero else { return nil }
        return AutoAdvancePlan(
            delay: delay, waitForAudio: options.waitForAudio,
            command: showingAnswer ? options.answerAction : options.questionAction
        )
    }

    public func answerTimer(at now: ContinuousClock.Instant = .now) -> Duration {
        guard let options = activeOptions, state.card != nil else { return .zero }
        let end = options.stopsTimerOnAnswer ? (revealedAt ?? now) : now
        return min(max(.zero, end - questionShownAt), options.answerTimeCap)
    }

    public func restartTimebox(at now: ContinuousClock.Instant = .now) {
        timeboxBeganAt = now
        timeboxReviewed = reviewedCount
    }

    public func timeboxProgress(at now: ContinuousClock.Instant = .now) -> StudyTimebox? {
        let reviewed = reviewedCount - timeboxReviewed
        guard timeboxLimit > .zero, now - timeboxBeganAt >= timeboxLimit, reviewed > 0 else { return nil }
        return StudyTimebox(reviewed: reviewed, limit: timeboxLimit)
    }

    /// "Maximum answer seconds" from the options of the card's home deck,
    /// as Anki caps the time a review is recorded as taking.
    private func answerTimeCap(for card: StudyCard) async throws(CoreError) -> Duration {
        try await options(for: card).answerTimeCap
    }

    /// The options of a card's home deck that studying it follows, read once
    /// per deck in a session.
    private func options(for card: StudyCard) async throws(CoreError) -> CardOptions {
        if let options = cardOptions[card.homeDeckID] { return options }
        let deck = try await store.core.getDeck(.with { $0.did = card.homeDeckID })
        let config = try await store.core.getDeckConfig(.with { $0.dcid = deck.normal.configID }).config
        let seconds = config.capAnswerTimeToSecs
        let answerAction: ReviewerCommand? = switch config.answerAction {
        case .answerAgain: .rateAgain
        case .answerHard: .rateHard
        case .answerGood: .rateGood
        case .showReminder: nil
        default: .buryCard
        }
        let options = CardOptions(
            answerTimeCap: .seconds(seconds > 0 ? Int(seconds) : 60),
            deckName: deck.name.replacingOccurrences(of: "\u{1F}", with: "::"),
            showsAnswerTimer: config.showTimer,
            stopsTimerOnAnswer: config.stopTimerOnAnswer,
            questionDelay: Self.autoAdvanceDelay(config.secondsToShowQuestion),
            answerDelay: Self.autoAdvanceDelay(config.secondsToShowAnswer),
            waitForAudio: config.waitForAudio,
            questionAction: config.questionAction == .showReminder ? nil : .showAnswer,
            answerAction: answerAction,
            audio: AudioOptions(
                autoplay: !config.disableAutoplay,
                replaysQuestionOnAnswer: !config.skipQuestionWhenReplayingAnswer
            )
        )
        cardOptions[card.homeDeckID] = options
        return options
    }

    private static func autoAdvanceDelay(_ seconds: Float) -> Duration {
        guard seconds.isFinite, seconds > 0 else { return .zero }
        return .milliseconds(Int64(min(9999, seconds) * 1000))
    }

    // MARK: Audio

    /// The collection's media folder, which cards' images, sounds and fonts
    /// come from.
    public var mediaFolder: URL {
        store.location.mediaFolder
    }

    /// What plays by itself when the shown side appears: the side's audio in
    /// order, unless the deck's options turn automatic playing off.
    public func soundsToAutoplay() -> [CardSound] {
        guard let card = state.card, audioOptions.autoplay else { return [] }
        return sounds(state.answer == nil ? card.question.audio : card.answer.audio)
    }

    /// What replaying the shown side plays: on the question side its audio;
    /// on the answer side the answer's audio, after the question's unless
    /// the deck's options skip the question.
    public func soundsToReplay() -> [CardSound] {
        guard let card = state.card else { return [] }
        if state.answer == nil {
            return sounds(card.question.audio)
        }
        return sounds((audioOptions.replaysQuestionOnAnswer ? card.question.audio : []) + card.answer.audio)
    }

    /// The sound behind one of the card's replay buttons, by the button's
    /// `data-play` id such as `q:0` or `a:1`.
    public func sound(forPlayButton id: String) -> CardSound? {
        guard let card = state.card, let (isQuestion, index) = PlayButtons.parse(id) else { return nil }
        let audio = isQuestion ? card.question.audio : card.answer.audio
        return audio.indices.contains(index) ? CardSound(audio[index], mediaFolder: store.location.mediaFolder) : nil
    }

    private func sounds(_ tags: [Anki_CardRendering_AVTag]) -> [CardSound] {
        tags.compactMap { CardSound($0, mediaFolder: store.location.mediaFolder) }
    }
}

/// The deck options that studying a card follows.
private struct CardOptions {
    var answerTimeCap: Duration
    var deckName: String
    var showsAnswerTimer: Bool
    var stopsTimerOnAnswer: Bool
    var questionDelay: Duration
    var answerDelay: Duration
    var waitForAudio: Bool
    var questionAction: ReviewerCommand?
    var answerAction: ReviewerCommand?
    var audio: AudioOptions
}

public struct AutoAdvancePlan: Equatable, Sendable {
    public let delay: Duration
    public let waitForAudio: Bool
    /// A nil command shows the time-elapsed reminder.
    public let command: ReviewerCommand?
}

public struct StudyTimebox: Equatable, Sendable {
    public let reviewed: Int
    public let limit: Duration
}

/// One side of one showing of a card. Showing the same card again, after an
/// undo for example, is another presentation.
public struct ShownSide: Hashable, Sendable {
    public let cardID: Int64
    public let isAnswer: Bool
    public let presentation: Int

    public init(cardID: Int64, isAnswer: Bool, presentation: Int) {
        self.cardID = cardID
        self.isAnswer = isAnswer
        self.presentation = presentation
    }
}

/// A review just answered: the rating and when the card comes back.
public struct AnsweredReview: Equatable, Sendable {
    /// Which review of the session this was, so the same rating twice in a
    /// row still counts as a new answer.
    public let number: Int
    public let rating: Rating
    /// The interval the rating gave, as its button showed it, such as "3d".
    public let interval: String
    /// The same interval spelt out for VoiceOver, such as "3 days"; empty
    /// until the core has described it, and when it could not.
    public internal(set) var spokenInterval = ""
}

private extension CoreError {
    /// Whether the core refused an answer because the card, or its place in
    /// the queue, is no longer as it was shown, which reading the queue again
    /// puts right. Other refusals, such as of a custom scheduler's data, have
    /// the same kind, so only the messages tell them apart; they are not
    /// translated (see `answer_card_inner` and `pop_entry` in rslib).
    var refusesOutdatedCard: Bool {
        kind == .invalidInput && (message.hasPrefix("card was modified") || message == "not at top of queue")
    }
}

extension Anki_Scheduler_SchedulingState {
    /// How long until a card in this state comes back, as Anki measures it
    /// for the interval shown on a rating's button.
    var intervalSeconds: Double? {
        switch kind {
        case .normal(let normal): normal.intervalSeconds
        case .filtered(let filtered):
            switch filtered.kind {
            case .preview(let preview): Double(preview.scheduledSecs)
            case .rescheduling(let rescheduling): rescheduling.originalState.intervalSeconds
            case nil: nil
            }
        case nil: nil
        }
    }
}

extension Anki_Scheduler_SchedulingState.Normal {
    var intervalSeconds: Double? {
        switch kind {
        case .new: 0
        case .learning(let learning): Double(learning.scheduledSecs)
        case .review(let review): Double(review.scheduledDays) * 86_400
        case .relearning(let relearning): Double(relearning.learning.scheduledSecs)
        case nil: nil
        }
    }
}

extension String {
    /// The core's text wraps each number in Unicode isolation marks, which
    /// are of no use in a single-language line.
    var withoutIsolationMarks: String {
        filter { $0 != "\u{2068}" && $0 != "\u{2069}" }
    }
}
