import AnkiCore
import AnkiProto
import CryptoKit
import Foundation

/// RWKV scheduling (ADR 0007, Android ADR-0009). The switch is the synced
/// collection config key `hayakiRwkvScheduling`. The core keeps the model
/// state and builds the review queue; the app downloads the weights, starts
/// preparation and shows the status.
public enum RwkvScheduling {
    public static let configKey = "hayakiRwkvScheduling"
    /// With RWKV scheduling on, choose the day's review cards once at the
    /// first study of the day. Absent means false.
    public static let dailyListConfigKey = "hayakiRwkvDailyList"

    /// Shared by every profile, outside the collection folders.
    public static var weightsDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "rwkv", directoryHint: .isDirectory)
    }

    static func isValid(_ data: Data, _ weights: Anki_ZzHayaki_RwkvWeights) -> Bool {
        UInt64(data.count) == weights.size
            && SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == weights.sha256
    }

    static func isValidFile(_ file: URL, _ weights: Anki_ZzHayaki_RwkvWeights) -> Bool {
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              UInt64(size) == weights.size,
              let handle = try? FileHandle(forReadingFrom: file) else {
            return false
        }
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try? handle.read(upToCount: 256 * 1024), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return digest == weights.sha256
    }

    /// Downloads the chosen model's weights here rather than in the core, so
    /// the download never holds the core's worker thread.
    static func ensureWeights(_ weights: Anki_ZzHayaki_RwkvWeights) async throws {
        let file = weightsDirectory.appending(path: weights.fileName)
        if isValidFile(file, weights) { return }
        guard let url = URL(string: weights.url) else {
            throw CoreError(kind: .invalidInput, message: "RWKV weights: invalid URL")
        }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200, isValid(data, weights) else {
            throw CoreError(kind: .invalidInput, message: "RWKV weights: size or SHA-256 does not match")
        }
        try FileManager.default.createDirectory(at: weightsDirectory, withIntermediateDirectories: true)
        let part = file.appendingPathExtension("\(UUID().uuidString).part")
        do {
            try data.write(to: part, options: .atomic)
            if FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) {
                _ = try FileManager.default.replaceItemAt(file, withItemAt: part)
            } else {
                try FileManager.default.moveItem(at: part, to: file)
            }
        } catch {
            try? FileManager.default.removeItem(at: part)
            throw error
        }
    }
}

/// What preparing a model asks of the core and the network, so that a test can
/// stand in for a model that cannot be prepared.
struct RwkvPreparation: Sendable {
    typealias Status = Anki_ZzHayaki_RwkvStatusResponse

    var status: @Sendable (CoreClient) async throws(CoreError) -> Status = { core async throws(CoreError) in
        try await core.rwkvStatus()
    }
    var download: @Sendable (Anki_ZzHayaki_RwkvWeights) async throws -> Void = { weights in
        try await RwkvScheduling.ensureWeights(weights)
    }
    var start: @Sendable (CoreClient) async throws -> Status = { core in
        try await core.prepareRwkv(.with { $0.weightsDir = RwkvScheduling.weightsDirectory.path(percentEncoded: false) })
    }
}

extension CollectionStore {
    public func rwkvStatus() async throws(CoreError) -> Anki_ZzHayaki_RwkvStatusResponse {
        let preparation = await rwkvPreparation
        return try await preparation.status(core)
    }

    /// Downloads the weights if needed and starts preparing the open
    /// collection in the background.
    @discardableResult
    @MainActor public func prepareRwkv() async throws -> Anki_ZzHayaki_RwkvStatusResponse {
        let status = try await rwkvStatus()
        if let current = preparingRwkv {
            if current.model == status.model {
                return try await current.task.value
            }
            current.task.cancel()
            preparingRwkv = nil
        }
        let preparation = rwkvPreparation
        let task = Task {
            do {
                try await preparation.download(status.weights)
                let response = try await preparation.start(core)
                rwkvRetry = nil
                return response
            } catch {
                // Choosing another model cancels this one's preparation.
                if !Task.isCancelled { postponeRwkv(status.model) }
                throw error
            }
        }
        preparingRwkv = (status.model, task)
        defer { if preparingRwkv?.task == task { preparingRwkv = nil } }
        let response = try await task.value
        signal(.studyQueues)
        return response
    }

    /// After a failed download, reading the decks again soon must not wait
    /// for another one. The learner can still ask for it in Settings.
    @MainActor private func postponeRwkv(_ model: Anki_ZzHayaki_RwkvModel) {
        rwkvRetry = (model, .now + .seconds(60))
    }

    @MainActor private func isRwkvPostponed(_ model: Anki_ZzHayaki_RwkvModel) -> Bool {
        guard let rwkvRetry, rwkvRetry.model == model else { return false }
        return ContinuousClock.now < rwkvRetry.at
    }

    public func setRwkvEnabled(_ enabled: Bool) async throws {
        let request = Anki_Config_SetConfigJsonRequest.with {
            $0.key = RwkvScheduling.configKey
            $0.valueJson = Data((enabled ? "true" : "false").utf8)
            $0.undoable = false
        }
        try await modify(.setConfigJson(request))
        if enabled { try await prepareRwkv() }
    }

    /// Whether RWKV fixes the day's review list at the first study of the day.
    public func rwkvDailyList() async throws -> Bool {
        do {
            let response = try await core.perform(.getConfigJson(.with { $0.val = RwkvScheduling.dailyListConfigKey }))
            return (try? JSONDecoder().decode(Bool.self, from: response.json)) ?? false
        } catch where error.kind == .notFoundError {
            return false
        }
    }

    public func setRwkvDailyList(_ enabled: Bool) async throws {
        let request = Anki_Config_SetConfigJsonRequest.with {
            $0.key = RwkvScheduling.dailyListConfigKey
            $0.valueJson = Data((enabled ? "true" : "false").utf8)
            $0.undoable = false
        }
        try await modify(.setConfigJson(request))
        // A config change carries no study-queue flag, yet the queues and counts depend on it.
        signal(.studyQueues)
    }

    /// Chooses the model, which syncs with the collection. With the switch on,
    /// prepares the new model right after.
    public func setRwkvModel(_ model: Anki_ZzHayaki_RwkvModel) async throws {
        let status = try await core.setRwkvModel(.with { $0.model = model })
        if status.enabled { try await prepareRwkv() }
    }

    public func prepareRwkvIfEnabled() async {
        _ = try? await startRwkvIfNeeded()
    }

    /// Starts a model that was not prepared yet. One that failed is left to
    /// the core, which tries again by itself after ten minutes: starting it at
    /// every read of the decks would signal a change, and so another read.
    private func startRwkvIfNeeded() async throws -> Anki_ZzHayaki_RwkvStatusResponse {
        let status = try await rwkvStatus()
        guard status.enabled, status.state == .notPrepared, await !isRwkvPostponed(status.model) else { return status }
        do {
            return try await prepareRwkv()
        } catch {
            try Task.checkCancellation()
            return try await rwkvStatus()
        }
    }

    /// Read a tree with counts after restoration and any replay triggered by the count itself.
    /// When the model cannot be prepared, the core counts by the usual schedule, and so does the tree.
    public func dueDeckTree() async throws -> Anki_Decks_DeckTreeNode {
        try await readingDueDeckTree { _, tree in tree }
    }

    /// Reads the tree as `dueDeckTree()` does and, in the same job, what
    /// `body` reads with it. The counts the reminders and widgets read for the
    /// days ahead cannot come in between.
    public func readingDueDeckTree<Value: Sendable>(
        _ body: @escaping @Sendable (CoreJob, Anki_Decks_DeckTreeNode) throws(CoreError) -> Value
    ) async throws -> Value {
        let countDecks = { @Sendable (core: CoreJob) throws(CoreError) -> Anki_Decks_DeckTreeNode in
            try core.perform(.deckTree(.with { $0.now = Int64(Date().timeIntervalSince1970) }))
        }
        var status = try await startRwkvIfNeeded()
        var pollDelayMs = 16
        var prepareRetries = 0
        for _ in 0..<480 {
            try Task.checkCancellation()
            if !status.enabled || status.state == .ready {
                let value = try await core.inOneJob { core throws(CoreError) -> Value? in
                    let tree = try countDecks(core)
                    let counted = try core.perform(.rwkvStatus())
                    guard !counted.enabled || counted.state == .ready else { return nil }
                    return try body(core, tree)
                }
                if let value { return value }
                status = try await rwkvStatus()
            } else if status.state == .preparing {
                try await Task.sleep(for: .milliseconds(pollDelayMs))
                pollDelayMs = min(pollDelayMs * 2, 250)
                status = try await rwkvStatus()
            } else if status.state == .notPrepared, prepareRetries < 2, await !isRwkvPostponed(status.model) {
                prepareRetries += 1
                status = try await startRwkvIfNeeded()
            } else {
                if status.state == .notPrepared, prepareRetries == 2 { await postponeRwkv(status.model) }
                break
            }
        }
        return try await core.inOneJob { core throws(CoreError) in try body(core, countDecks(core)) }
    }
}
