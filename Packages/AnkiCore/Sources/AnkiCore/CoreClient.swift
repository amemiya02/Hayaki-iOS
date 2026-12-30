import AnkiProto
import Foundation
import Synchronization

/// The app's single way into Anki's core.
///
/// Every method of the core is available as a typed async method generated
/// from the core's descriptor set (see `Generated/CoreCalls.swift`), for
/// example `getDeckNames(_:)`. All of them run, one at a time and in the order
/// they were made, on one dedicated worker thread owned by the client: never
/// on the main thread and never on Swift's shared concurrency pool.
///
/// A long operation is started with `start(_:)` instead, which adds progress
/// reports and cancellation. Those use a second thread owned by the client,
/// the monitor, which reads progress and media sync results and makes the
/// core's abort calls without waiting behind the operation they refer to.
/// Sync status also has its own worker because the core releases its
/// collection lock while waiting on the sync server, and so has the wait for
/// a backup, which the core writes on a thread of its own.
///
/// A failed call throws `CoreError` with the core's error kind and its
/// localised message. After a panic inside the core (`CoreError.isPanic`) the
/// client replaces its backend, because a panic can leave the core's
/// collection lock poisoned. A collection that was open is opened again before
/// the next call; until that succeeds, calls throw the error from opening it.
public final class CoreClient: Sendable {
    /// The Anki release bundled with the app, generated during the core build.
    public static let embeddedVersion = embeddedAnkiVersion

    private let worker: WorkerThread
    private let monitor: WorkerThread
    private let syncStatusWorker: WorkerThread
    private let backupWorker: WorkerThread
    private let backend: Mutex<Backend?>
    /// The encoded `BackendInit`, kept to replace the backend after a panic.
    private let initRequest: Data

    private struct OpenCollection {
        let call: CoreCall<Anki_Generic_Empty>
        /// Set once a panic has cost the backend this collection: until when
        /// to wait for the old backend to let go of its files.
        var lostUntil: ContinuousClock.Instant?
    }
    /// The collection the learner's calls are meant for, if one is open.
    private let collection = Mutex<OpenCollection?>(nil)

    /// Starts the core in exactly one language, the one the app's own screens
    /// resolved to, given as a BCP 47 tag such as `"en"`, `"ja"` or `"zh-CN"`.
    /// The core's messages, including error messages, use this language.
    public init(language: String) async throws(CoreError) {
        let initRequest: Data
        do {
            initRequest = try Anki_Backend_BackendInit.with { $0.preferredLangs = [language] }.serializedData()
        } catch {
            throw CoreError(kind: .protoError, message: String(
                localized: "Could not encode the core's settings: \(error.localizedDescription)", bundle: .module
            ))
        }
        let worker = WorkerThread(name: "Hayaki Core")
        let opened = await worker.run { () -> Result<Backend, CoreError> in
            do throws(CoreError) {
                return .success(try Backend(init: initRequest))
            } catch {
                return .failure(error)
            }
        }
        switch opened {
        case .success(let backend):
            self.worker = worker
            self.monitor = WorkerThread(name: "Hayaki Core Monitor")
            self.syncStatusWorker = WorkerThread(name: "Hayaki Sync Status")
            self.backupWorker = WorkerThread(name: "Hayaki Backup")
            self.initRequest = initRequest
            self.backend = Mutex(backend)
        case .failure(let error):
            worker.stop()
            throw error
        }
    }

    deinit {
        monitor.stop()
        syncStatusWorker.stop()
        backupWorker.stop()
        // Close the backend on the worker too, after any calls still queued.
        let backend = backend.withLock { $0.take() }
        worker.submit { [backend] in withExtendedLifetime(backend) {} }
        _ = consume backend
        worker.stop()
    }

    /// Runs one call on the worker thread and returns its typed response.
    public func perform<Response>(_ call: CoreCall<Response>) async throws(CoreError) -> Response {
        try await worker.run { self.execute(call) }.get()
    }

    /// Runs `body` as one job on the worker thread, for reads that belong
    /// together: they wait for the calls queued before them once, not between
    /// each other, and nothing changes the collection halfway. Calls made
    /// meanwhile wait for the whole job, so keep it to quick ones.
    public func inOneJob<Value: Sendable>(
        _ body: @escaping @Sendable (CoreJob) throws(CoreError) -> Value
    ) async throws(CoreError) -> Value {
        try await worker.run { () -> Result<Value, CoreError> in
            do throws(CoreError) {
                return .success(try body(CoreJob(client: self)))
            } catch {
                return .failure(error)
            }
        }.get()
    }

    /// Checks sync status without delaying other collection reads while the
    /// core is waiting for the server's metadata.
    public func lookupSyncStatus(_ auth: Anki_Sync_SyncAuth) async throws(CoreError) -> Anki_Sync_SyncStatusResponse {
        try await syncStatusWorker.run { self.call(.syncStatus(auth)) }.get()
    }

    /// Makes a backup without delaying other calls while its file is written:
    /// the worker only copies the collection for it. Returns once the file is
    /// complete, or false if the core sees no need for a backup yet.
    /// Begin no other backup and do not close the collection until then: only
    /// the first call to ask the core hears that the file could not be written.
    public func createBackupInBackground(_ request: Anki_Collection_CreateBackupRequest) async throws(CoreError) -> Bool {
        var request = request
        request.waitForCompletion = false
        let copying = request
        // Only the backend that writes the file knows whether it could, and a
        // panic in a later call replaces the client's.
        let (begun, backend) = await worker.run {
            (self.execute(.createBackup(copying)), self.backend.withLock { $0 })
        }
        guard try begun.get().val else { return false }
        _ = try await backupWorker.run { self.call(.awaitBackupCompletion(), on: backend) }.get()
        return true
    }

    /// Makes a backup even if the core counts the collection as backed up. It
    /// does so from the moment it copies the collection for a backup until it
    /// closes it or the modified time changes, whether or not the file could
    /// be written. So that time takes a step while the core makes the copy,
    /// and then goes back, or the next sync would look for a change. The
    /// collection stays open: on a full disk it could not be opened again.
    /// This clears the undo history, as every direct write does.
    public func createBackupAgain(_ request: Anki_Collection_CreateBackupRequest) async throws(CoreError) {
        var request = request
        request.force = true
        request.waitForCompletion = false
        let copying = request
        _ = try await worker.run { () -> Result<Anki_Generic_Empty, CoreError> in
            let step = { (sql: String) in
                self.execute(.runDbCommand(.with {
                    $0.json = Data(#"{"kind":"query","sql":"\#(sql)","args":[],"first_row_only":false}"#.utf8)
                }))
            }
            if case .failure(let error) = step("update col set mod = mod + 1") { return .failure(error) }
            let copied = self.execute(.createBackup(copying))
            // If this fails, the next sync finds nothing to send.
            _ = step("update col set mod = mod - 1")
            return copied.flatMap { _ in self.execute(.awaitBackupCompletion()) }
        }.get()
    }

    /// When the collection was last modified, in milliseconds: what the core
    /// goes by to tell whether it needs a backup or a sync.
    public func collectionModifiedTime() async throws(CoreError) -> Int64 {
        let response = try await runDbCommandProto(.with {
            $0.json = Data(#"{"kind":"query","sql":"select mod from col","args":[],"first_row_only":true}"#.utf8)
        })
        return response.result.rows.first?.fields.first?.longValue ?? 0
    }

    /// Updates just the scheduler preferences on the core's serialized worker.
    public func updateSchedulingPreferences(
        _ update: @Sendable @escaping (inout Anki_Config_Preferences.Scheduling) -> Void
    ) async throws(CoreError) -> Anki_Collection_OpChanges {
        try await worker.run {
            self.execute(.getPreferences()).flatMap { latest in
                var scheduling = latest.scheduling
                update(&scheduling)
                return self.execute(.setPreferences(.with { $0.scheduling = scheduling }))
            }
        }.get()
    }

    /// Reads a page with one browser's columns and row mode. The core shares
    /// both settings among all browser windows, so no other call may run
    /// between configuring the page and retrieving its rows.
    public func browserRows(ids: [Int64], columns: [String], notesMode: Bool) async throws(CoreError)
        -> [Int64: Anki_Search_BrowserRow]
    {
        try await worker.run { () -> Result<[Int64: Anki_Search_BrowserRow], CoreError> in
            do throws(CoreError) {
                let key = Anki_Config_ConfigKey.BoolEnum.browserTableShowNotesMode
                let preferredMode = try self.execute(.getConfigBool(.with { $0.key = key })).get().val
                _ = try self.execute(.setActiveBrowserColumns(.with { $0.vals = columns })).get()
                let temporarilyChangesMode = preferredMode != notesMode
                if temporarilyChangesMode {
                    _ = try self.execute(.runDbCommand(.with {
                        $0.json = Data(#"{"kind":"begin"}"#.utf8)
                    })).get()
                }
                let result = Result<[Int64: Anki_Search_BrowserRow], CoreError> { () throws(CoreError) in
                    if temporarilyChangesMode {
                        _ = try self.execute(.setConfigBool(.with {
                            $0.key = key
                            $0.value = notesMode
                        })).get()
                    }
                    var rows: [Int64: Anki_Search_BrowserRow] = [:]
                    for id in ids {
                        // The search's IDs may include a row that was since deleted.
                        if let row = try? self.execute(.browserRowForId(.with { $0.val = id })).get() {
                            rows[id] = row
                        }
                    }
                    return rows
                }
                if temporarilyChangesMode {
                    // A read should leave both the saved preference and sync timestamps intact.
                    _ = try self.execute(.runDbCommand(.with {
                        $0.json = Data(#"{"kind":"rollback"}"#.utf8)
                    })).get()
                }
                return result
            } catch {
                return .failure(error)
            }
        }.get()
    }

    /// Updates only the exact mark tag using the latest note on the serialized worker.
    public func toggleNoteMark(_ noteID: Int64) async throws(CoreError) -> (marked: Bool, changes: Anki_Collection_OpChanges) {
        try await worker.run {
            self.execute(.getNote(.with { $0.nid = noteID })).flatMap { current in
                var note = current
                let isMark = { (tag: String) in tag.caseInsensitiveCompare("marked") == .orderedSame }
                let marked = !note.tags.contains(where: isMark)
                if marked {
                    note.tags.append("marked")
                } else {
                    note.tags.removeAll(where: isMark)
                }
                return self.execute(.updateNotes(.with { $0.notes = [note] })).map { (marked, $0) }
            }
        }.get()
    }

    /// Atomically applies an undo offer if the core is still at the expected step.
    public func undo(ifLastStep step: UInt32) async throws(CoreError) -> Anki_Collection_OpChangesAfterUndo? {
        try await worker.run {
            self.execute(.getUndoStatus()).flatMap { status in
                guard status.lastStep == step, !status.undo.isEmpty else { return .success(nil) }
                return self.execute(.undo()).map(Optional.some)
            }
        }.get()
    }

    /// Starts a long operation on the worker thread, queued behind earlier
    /// calls like any other, and returns at once. The operation polls the
    /// core's progress every `pollingInterval` while it runs; the core itself
    /// refreshes its progress at most every 0.1 seconds.
    ///
    /// Cancellation reaches the core through `abortCall`. The default,
    /// `SetWantsAbort`, sets the core's abort flag, which only operations that
    /// report progress check, so `cancel()` stops those. Signing in to a sync
    /// server and syncing the collection have an abort call of their own and
    /// must pass `.abortSync()`. Use `startMediaSync(_:)` for media.
    public func start<Response>(
        _ call: CoreCall<Response>,
        abortingWith abortCall: CoreCall<Anki_Generic_Empty> = .setWantsAbort(),
        pollingInterval: Duration = .milliseconds(100)
    ) -> LongOperation<Response> {
        let operation = LongOperation<Response> { operation in
            self.monitor.submit { self.abort(operation, with: abortCall) }
        }
        worker.submit {
            // Whatever the core reports before the operation begins belongs to
            // an earlier one.
            let stale = (try? self.call(.latestProgress()).get()) ?? Anki_Collection_Progress()
            guard operation.begin(staleProgress: stale) else {
                operation.finish(.failure(.interrupted))
                return
            }
            operation.finish(self.execute(call))
        }
        Task {
            await self.poll(operation, abortingWith: abortCall, every: pollingInterval)
        }
        return operation
    }

    /// Starts Anki's background media sync. The worker starts the transfer
    /// against the open collection and is free to handle other calls while
    /// the monitor collects progress, the final result and any error.
    public func startMediaSync(_ auth: Anki_Sync_SyncAuth) -> LongOperation<Anki_Generic_Empty> {
        let operation = LongOperation<Anki_Generic_Empty> { operation in
            self.monitor.submit { self.abort(operation, with: .abortMediaSync()) }
        }
        worker.submit {
            let stale = (try? self.call(.latestProgress()).get()) ?? Anki_Collection_Progress()
            guard operation.begin(staleProgress: stale) else {
                operation.finish(.failure(.interrupted))
                return
            }
            switch self.execute(.syncMedia(auth)) {
            case .success:
                Task { await self.pollMediaSync(operation) }
            case .failure(let error):
                operation.finish(.failure(error))
            }
        }
        return operation
    }

    /// Discards the derived media sync database so the next sign-in can
    /// reconcile the existing files against its own server's change sequence.
    /// The worker excludes other collection calls. An inactive media status
    /// means the core has joined the background task and closed its database.
    public func resetMediaDatabase(at database: URL) async throws(CoreError) {
        let result: Result<Void, CoreError> = await worker.run {
            self.execute(.mediaSyncStatus()).flatMap { status in
                guard !status.active else {
                    return .failure(CoreError(kind: .invalidInput, message: String(localized: "Media sync is still running.", bundle: .module)))
                }
                do {
                    for suffix in ["-wal", "-shm", ""] {
                        let file = URL(filePath: database.path() + suffix)
                        do {
                            try FileManager.default.removeItem(at: file)
                        } catch let error as CocoaError where error.code == .fileNoSuchFile {
                            continue
                        }
                    }
                    return .success(())
                } catch {
                    return .failure(CoreError(kind: .ioError, message: error.localizedDescription))
                }
            }
        }
        try result.get()
    }

    // MARK: Worker thread

    fileprivate func execute<Response>(_ call: CoreCall<Response>) -> Result<Response, CoreError> {
        if call.method != CoreMethod.Collection.openCollection, let error = reopenLostCollection() {
            return .failure(error)
        }
        let result = self.call(call)
        if case .failure(let error) = result, error.isPanic {
            replaceBackend()
        }
        switch (call.method, result) {
        case (CoreMethod.Collection.openCollection, .success):
            let opened = (call as? CoreCall<Anki_Generic_Empty>).map { OpenCollection(call: $0) }
            collection.withLock { $0 = opened }
        case (CoreMethod.Collection.closeCollection, .success),
             // Exporting closes the collection, even if it then fails.
             (CoreMethod.ImportExport.exportCollectionPackage, _):
            collection.withLock { $0 = nil }
        default:
            break
        }
        return result
    }

    /// If a new backend cannot be opened the old one stays, and later calls
    /// report whatever it reports.
    func replaceBackend() {
        guard let fresh = try? Backend(init: initRequest) else { return }
        backend.withLock { $0 = fresh }
        collection.withLock { $0?.lostUntil = .now + .seconds(2) }
    }

    /// Opens the collection again if a panic closed it, and returns the error
    /// if that fails. The old backend locks the files until it is released,
    /// and another thread may still be in a call to it, so this tries again
    /// for a moment. A later call tries anew.
    private func reopenLostCollection() -> CoreError? {
        guard let lost = collection.withLock({ $0 }), let deadline = lost.lostUntil else { return nil }
        while true {
            switch call(lost.call) {
            case .success:
                collection.withLock { $0?.lostUntil = nil }
                return nil
            case .failure(let error):
                if error.isPanic { replaceBackend() }
                guard ContinuousClock.now < deadline else { return error }
                Thread.sleep(forTimeInterval: 0.02)
            }
        }
    }

    // MARK: Monitor thread

    private func pollMediaSync(_ operation: LongOperation<Anki_Generic_Empty>) async {
        while !operation.isFinished {
            await monitor.run {
                self.abort(operation, with: .abortMediaSync())
                switch self.call(.mediaSyncStatus()) {
                case .success(let status):
                    if status.hasProgress {
                        operation.report(.with { $0.value = .mediaSync(status.progress) })
                    }
                    if !status.active { operation.finish(.success(.init())) }
                case .failure(let error):
                    operation.finish(.failure(error))
                }
            }
            if !operation.isFinished { try? await Task.sleep(for: .milliseconds(100)) }
        }
    }

    /// Polls until the operation has finished. Only the sleeping happens on
    /// the concurrency pool; each poll is a quick call on the monitor thread.
    private func poll<Response>(
        _ operation: LongOperation<Response>,
        abortingWith abortCall: CoreCall<Anki_Generic_Empty>,
        every interval: Duration
    ) async {
        while !operation.isFinished {
            try? await Task.sleep(for: interval)
            await monitor.run {
                // Repeated while cancelled: the core clears its abort flag when
                // an operation sets up its progress reporting, and a sync only
                // becomes abortable once it has registered itself, so a request
                // that arrived just before either would otherwise be lost.
                self.abort(operation, with: abortCall)
                if case .success(let progress) = self.call(.latestProgress()) {
                    operation.report(progress)
                }
            }
        }
    }

    private func abort<Response>(_ operation: LongOperation<Response>, with abortCall: CoreCall<Anki_Generic_Empty>) {
        operation.abortIfCancelled {
            _ = self.call(abortCall)
        }
    }

    // MARK: Either thread

    /// Runs a call on the current thread.
    private func call<Response>(_ call: CoreCall<Response>) -> Result<Response, CoreError> {
        self.call(call, on: backend.withLock { $0 })
    }

    private func call<Response>(_ call: CoreCall<Response>, on backend: Backend?) -> Result<Response, CoreError> {
        guard let backend else {
            return .failure(CoreError(kind: .invalidInput, message: String(localized: "The core has been closed.", bundle: .module)))
        }
        return call.encodedRequest()
            .flatMap { backend.run(call.method, input: $0) }
            .flatMap(call.decode)
    }
}

/// The core on its worker thread, for the length of one
/// `CoreClient.inOneJob(_:)`: each call runs at once and returns its response.
public struct CoreJob {
    fileprivate let client: CoreClient

    public func perform<Response>(_ call: CoreCall<Response>) throws(CoreError) -> Response {
        try client.execute(call).get()
    }
}
