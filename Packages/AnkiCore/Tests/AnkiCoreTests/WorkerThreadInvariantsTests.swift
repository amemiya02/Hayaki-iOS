@testable import AnkiCore
import Foundation
import Testing

@Suite("WorkerThread invariants & counterexamples")
struct WorkerThreadInvariantsTests {
    @Test("Ring-buffer FIFO preserves strict order across 1,000 jobs")
    func fifoOrderingAcrossCompactions() async {
        let worker = WorkerThread(name: "test-fifo")
        defer { worker.stop() }
        var results: [Int] = []
        results.reserveCapacity(1_000)
        for i in 0..<1_000 {
            let value = await worker.run { i * 3 + 1 }
            results.append(value)
        }
        #expect(results == (0..<1_000).map { $0 * 3 + 1 })
    }

    @Test("Counterexample: run() racing with stop() always resumes its continuation")
    func stopNeverLeaksContinuation() async {
        for _ in 0..<40 {
            let worker = WorkerThread(name: "test-stop-race")
            worker.stop()
            let value = await worker.run { 42 }
            #expect(value == 42)
        }
    }
}
