// DATA › Sync: when sync runs (on network return, with exponential backoff) ≈ Android's WorkManager constraints +
// `BackoffPolicy.EXPONENTIAL`, tested like `WorkManagerTestInitHelper` + `TestDriver`.

import Foundation
import Testing
@testable import POS

/// ≈ `PosSyncSchedulerTest`. The sleep is recorded instead of waited.
@Suite struct PosSyncSchedulerTests {
    final class Recorder: Sendable {
        let sleeps = StateStream<[Double]>([])
        let runs = StateStream<[Int]>([])
    }

    @Test func `given nothing scheduled then status says so`() {
        let scheduler = PosSyncScheduler(networkMonitor: FakeNetworkMonitor()) { _ in .success }
        #expect(scheduler.status.value == "No sync scheduled yet")
    }

    @Test func `given a sync request then it waits on a network connection`() async throws {
        let network = FakeNetworkMonitor(online: false)
        let recorder = Recorder()
        let scheduler = PosSyncScheduler(networkMonitor: network) { attempt in recorder.runs.update { $0.append(attempt) }; return .success }
        await scheduler.enqueue()
        try await Task.sleep(for: .milliseconds(100))
        #expect(recorder.runs.value.isEmpty)
        network.online.set(true)
        await scheduler.idle()
        #expect(recorder.runs.value == [0])
        #expect(scheduler.status.value == "SUCCEEDED · 0 in chain")
    }

    @Test func `given a sync request then it backs off exponentially`() async {
        let recorder = Recorder()
        let scheduler = PosSyncScheduler(networkMonitor: FakeNetworkMonitor(), sleep: { s in recorder.sleeps.update { $0.append(s) } }) { attempt in
            recorder.runs.update { $0.append(attempt) }
            return attempt < 3 ? .retry : .success
        }
        await scheduler.enqueue()
        await scheduler.idle()
        #expect(recorder.runs.value == [0, 1, 2, 3])
        #expect(recorder.sleeps.value == [10, 20, 40])
    }

    @Test func `given repeated requests then they append to one chain instead of being dropped`() async {
        let recorder = Recorder()
        let scheduler = PosSyncScheduler(networkMonitor: FakeNetworkMonitor()) { attempt in
            recorder.runs.update { $0.append(attempt) }
            try? await Task.sleep(for: .milliseconds(20))
            return .success
        }
        await scheduler.enqueue()
        await scheduler.enqueue()
        await scheduler.enqueue()
        await scheduler.idle()
        #expect(recorder.runs.value.count == 3)
    }
}
