// PRESENTATION: one sale's details and its conflict actions ≈ Android's `TransactionDetailViewModelTest`.

import Foundation
import Testing
@testable import POS

/// ≈ `TransactionDetailViewModelTest`.
@MainActor
@Suite struct TransactionDetailViewModelTests {
    let f: RepoFixture
    let payments = FakePaymentProcessor()
    init() throws { f = try RepoFixture() }

    private func viewModel(_ id: String) -> TransactionDetailViewModel {
        TransactionDetailViewModel(id: id, repository: f.repository, resolver: ConflictResolver(repository: f.repository, payments: payments))
    }

    private func conflict() async throws -> String {
        let draft = try await f.paidSale([CartLine(product: Catalog.hotDog, quantity: 1)], method: .cardTerminal,
                                         payment: .approved(reference: "pi_1", cardLast4: "4242"))
        try await f.dao.markRejected(id: draft.id, status: .conflict, reason: "INVENTORY_EXHAUSTED", conflictBarcode: Catalog.hotDog.barcode)
        return draft.id
    }

    @Test func `given a saved sale then the transaction and only its events are observed live`() async throws {
        let id = try await conflict()
        let other = try await f.paidSale([CartLine(product: Catalog.popcorn, quantity: 1)])
        try await f.repository.logEvent(id: other.id, type: "OTHER", detail: nil)
        let vm = viewModel(id)
        let observing = Task { await vm.observe() }
        defer { observing.cancel() }
        await eventually { vm.transaction?.status == .conflict }
        #expect(vm.transaction?.conflictItemName == "Hot Dog")
        #expect(!vm.events.contains { $0.type == "OTHER" } && vm.events.first?.type == "CREATED")
    }

    @Test func `given an unknown id then transaction stays null and actions are no-ops`() {
        let vm = viewModel("nope")
        #expect(vm.transaction == nil)
        #expect(vm.onVoidAndRefund() == nil && vm.onManagerOverride() == nil && vm.onShipToHome() == nil)
    }

    @Test func `given a conflict when void and refund succeeds then it is voided and the reference shown`() async throws {
        let vm = viewModel(try await conflict())
        let observing = Task { await vm.observe() }
        defer { observing.cancel() }
        await eventually { vm.transaction != nil }
        await vm.onVoidAndRefund()?.value
        #expect(vm.message == "Refunded (re_test)" && !vm.isResolving)
        await eventually { vm.transaction?.status == .voided }
    }

    @Test func `given a conflict when the refund fails then the error shows and the sale stays in conflict`() async throws {
        payments.refundResult.set(.error(message: "Refund failed (500)"))
        let id = try await conflict()
        let vm = viewModel(id)
        let observing = Task { await vm.observe() }
        defer { observing.cancel() }
        await eventually { vm.transaction != nil }
        await vm.onVoidAndRefund()?.value
        #expect(vm.message == "Refund failed (500)")
        #expect(try await f.dao.record(id: id)?.status == .conflict)
    }

    @Test func `given a resolution in flight then resolving is true and extra taps are ignored`() async throws {
        let vm = viewModel(try await conflict())
        let observing = Task { await vm.observe() }
        defer { observing.cancel() }
        await eventually { vm.transaction != nil }
        let first = vm.onShipToHome()
        #expect(vm.isResolving && vm.onManagerOverride() == nil)
        await first?.value
        #expect(!vm.isResolving)
    }

    @Test func `given a conflict when manager override is used then it is requeued and a sync is asked for`() async throws {
        let id = try await conflict()
        let vm = viewModel(id)
        let observing = Task { await vm.observe() }
        defer { observing.cancel() }
        await eventually { vm.transaction != nil }
        let before = f.scheduler.requests
        await vm.onManagerOverride()?.value
        #expect(try await f.dao.record(id: id)?.status == .pending && f.scheduler.requests == before + 1)
    }

    @Test func `given a conflict when ship to home is used then the conflict closes without a refund`() async throws {
        let id = try await conflict()
        let vm = viewModel(id)
        let observing = Task { await vm.observe() }
        defer { observing.cancel() }
        await eventually { vm.transaction != nil }
        await vm.onShipToHome()?.value
        #expect(try await f.dao.record(id: id)?.status == .shipToHome && payments.refunds.value.isEmpty)
    }
}
