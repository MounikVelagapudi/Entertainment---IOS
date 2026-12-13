// PRESENTATION: the sales list + filters ≈ Android's `ActivityViewModelTest`.

import Foundation
import Testing
@testable import POS

/// ≈ `ActivityViewModelTest`.
@MainActor
@Suite struct ActivityViewModelTests {
    /// Filter chips: label text + which statuses each one shows ≈ Android's `enum class ActivityFilter(label, statuses)`.
    @Test func `filters have the Android labels and status sets`() {
        #expect(ActivityFilter.allCases.map(\.label) == ["All", "Needs attention", "Pending", "Synced", "Resolved"])
        #expect(ActivityFilter.all.statuses == nil)                         // nil = show everything
        #expect(ActivityFilter.attention.statuses == [.conflict, .failed, .awaitingPayment])
        #expect(ActivityFilter.resolved.statuses == [.voided, .shipToHome])
    }

    let f: RepoFixture
    init() throws { f = try RepoFixture() }

    private func sale(_ status: SyncStatus) async throws -> String {
        let draft = try await f.paidSale([CartLine(product: Catalog.popcorn, quantity: 1)])
        switch status {
        case .pending: break
        case .synced: try await f.dao.markSynced(id: draft.id, serverReference: "TXN")
        default: try await f.dao.markRejected(id: draft.id, status: status, reason: "X", conflictBarcode: nil)
        }
        return draft.id
    }

    @Test func `given a fresh screen then the first state is empty with no message`() {
        let vm = ActivityViewModel(repository: f.repository)
        #expect(vm.uiState == ActivityUiState())
    }

    @Test func `given each filter then only matching statuses come through, live`() async throws {
        let vm = ActivityViewModel(repository: f.repository)
        let observing = Task { await vm.observe() }
        defer { observing.cancel() }
        _ = try await sale(.pending)
        _ = try await sale(.synced)
        _ = try await sale(.conflict)
        await eventually { vm.uiState.transactions.map(\.status).sorted { $0.rawValue < $1.rawValue } == [.conflict, .pending, .synced] }
        vm.onFilterSelected(.attention)
        #expect(vm.uiState.transactions.map(\.status) == [.conflict])
        vm.onFilterSelected(.synced)
        #expect(vm.uiState.transactions.map(\.status) == [.synced])
        _ = try await sale(.synced)
        await eventually { vm.uiState.transactions.count == 2 }
    }

    @Test(arguments: SyncStatus.allCases)
    func `given any sync status then exactly one narrow filter matches it`(status: SyncStatus) {
        let matches = ActivityFilter.allCases.filter { $0.statuses?.contains(status) == true }
        #expect(matches.count == 1)
    }

    @Test func `given sync now is tapped then the repo is asked to sync and a message shows`() {
        let vm = ActivityViewModel(repository: f.repository)
        vm.onSyncNow()
        #expect(f.scheduler.requests == 1 && vm.uiState.message == "Sync requested -- runs once online")
    }

    @Test func `given synced sales when pruned then the count is reported`() async throws {
        _ = try await sale(.synced)
        _ = try await sale(.pending)
        let vm = ActivityViewModel(repository: f.repository)
        await vm.onPruneSynced().value
        #expect(vm.uiState.message == "Removed 1 synced sales")
        await vm.onPruneSynced().value
        #expect(vm.uiState.message == "Removed 0 synced sales")
    }
}
