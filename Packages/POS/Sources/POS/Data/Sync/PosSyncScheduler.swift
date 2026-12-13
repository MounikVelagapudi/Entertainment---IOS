import Foundation

/// Runs `PosSyncWorker` passes one after another, only while online, with exponential backoff.
/// ≈ Android's `PosSyncScheduler` + **WorkManager** (`enqueueUniqueWork("pos_sync", APPEND_OR_REPLACE, ...)`).
///
/// iOS has no WorkManager. The closest is **`BGTaskScheduler`** (background tasks), but iOS decides when those run
/// (minutes to hours later), which is useless for a demo. So this is an in-app queue: it does the same job while the
/// app is open, and anything left PENDING is picked up again when the POS tab opens (`syncPending()` at start-up),
/// which is the same safety net Android relies on.
///
/// An **`actor`** ≈ a class guarded by a `Mutex`: one caller at a time, so the queue can't get mixed up.
actor PosSyncScheduler: SyncScheduling {

    static let backoffSeconds: Double = 10

    private let worker: @Sendable (Int) async -> PosSyncWorker.Result
    private let networkMonitor: any NetworkMonitor
    /// Injectable wait, so tests don't really sleep ≈ a TestDispatcher's virtual time.
    private let sleep: @Sendable (Double) async -> Void

    /// How many passes are waiting, including the one running ≈ the length of the unique work chain.
    private var queued = 0
    private var runner: Task<Void, Never>?
    /// "No sync scheduled yet", "ENQUEUED (attempt 2) · 1 in chain", ... ≈ `observeStatus()`.
    nonisolated let status = StateStream("No sync scheduled yet")

    init(
        networkMonitor: any NetworkMonitor,
        sleep: @escaping @Sendable (Double) async -> Void = { try? await Task.sleep(for: .seconds($0)) },
        worker: @escaping @Sendable (Int) async -> PosSyncWorker.Result
    ) {
        self.networkMonitor = networkMonitor
        self.sleep = sleep
        self.worker = worker
    }

    /// Queues one more pass ≈ `requestSync()`. **`nonisolated`** = callable without `await`
    /// (it just hands the work to the actor in a `Task`, like `scope.launch { }`).
    nonisolated func requestSync() {
        Task { await self.enqueue() }
    }

    /// Not KEEP -- a run already mid-flight has read its PENDING list and would miss this sale.
    /// APPEND queues one more pass behind it; extra passes are no-ops.
    func enqueue() {
        queued += 1
        publish(state: runner == nil ? "ENQUEUED" : "RUNNING", attempt: 0)
        if runner == nil {
            runner = Task { await runChain() }
        }
    }

    /// Waits until the current chain is empty. For tests ≈ `WorkManagerTestInitHelper` + draining work.
    func idle() async {
        await runner?.value
    }

    private func runChain() async {
        while queued > 0 {
            var attempt = 0
            while true {
                // ≈ `setRequiredNetworkType(CONNECTED)`: wait for the first `true`.
                publish(state: "ENQUEUED", attempt: attempt)
                for await online in networkMonitor.isOnline where online { break }
                if Task.isCancelled { return }

                publish(state: "RUNNING", attempt: attempt)
                let result = await worker(attempt)
                if result == .retry {
                    // ≈ `BackoffPolicy.EXPONENTIAL, 10 s`: 10 s, 20 s, 40 s, ...
                    let delay = Self.backoffSeconds * pow(2, Double(attempt))
                    attempt += 1
                    publish(state: "ENQUEUED", attempt: attempt)
                    await sleep(delay)
                    continue
                }
                queued -= 1
                publish(state: result == .success ? "SUCCEEDED" : "FAILED", attempt: attempt)
                break
            }
        }
        runner = nil
    }

    private func publish(state: String, attempt: Int) {
        let attemptText = attempt > 0 ? " (attempt \(attempt + 1))" : ""
        status.set("\(state)\(attemptText) · \(queued) in chain")
    }
}
