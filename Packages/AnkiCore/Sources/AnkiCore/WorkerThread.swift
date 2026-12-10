import Foundation
import Synchronization

/// A thread of its own that runs submitted jobs one at a time, in the order
/// they were submitted. Jobs never run on the main thread or on Swift's shared
/// concurrency pool.
final class WorkerThread: Sendable {
    private struct Queue {
        var jobs: [(@Sendable () -> Void)?] = []
        var head = 0
        var stopped = false

        mutating func push(_ job: @escaping @Sendable () -> Void) {
            jobs.append(job)
        }

        mutating func pop() -> (@Sendable () -> Void)? {
            guard head < jobs.count else { return nil }
            let job = jobs[head]
            jobs[head] = nil
            head += 1
            if head >= 64 && head * 2 >= jobs.count {
                jobs.removeFirst(head)
                head = 0
            } else if head == jobs.count {
                jobs.removeAll(keepingCapacity: true)
                head = 0
            }
            return job
        }
    }

    private let queue = Mutex(Queue())
    /// Signalled once per submitted job and once more on stop.
    private let wakeUp = DispatchSemaphore(value: 0)

    init(name: String) {
        let thread = Thread { [self] in runLoop() }
        thread.name = name
        // Secondary threads get 512 KB by default; the core's SQLite, template
        // and search code expect a main-thread-sized stack.
        thread.stackSize = 8 << 20
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    /// Queues a job. Returns false if the worker was already stopped.
    @discardableResult
    func submit(_ job: @escaping @Sendable () -> Void) -> Bool {
        let accepted = queue.withLock { queue in
            guard !queue.stopped else { return false }
            queue.push(job)
            return true
        }
        if accepted { wakeUp.signal() }
        return accepted
    }

    /// Runs `body` on this thread and returns its result to the awaiting task.
    /// If `stop()` raced with submission, runs `body` directly so the
    /// continuation is guaranteed to resume and never leaks.
    func run<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            let accepted = submit { continuation.resume(returning: body()) }
            if !accepted {
                continuation.resume(returning: body())
            }
        }
    }

    /// Lets the thread finish the jobs already queued, then end.
    func stop() {
        queue.withLock { $0.stopped = true }
        wakeUp.signal()
    }

    private func runLoop() {
        while true {
            wakeUp.wait()
            let job = queue.withLock { $0.pop() }
            // Only the stop signal finds the queue empty.
            guard let job else { return }
            autoreleasepool { job() }
        }
    }
}
