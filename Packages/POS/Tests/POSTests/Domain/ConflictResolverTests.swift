// DOMAIN: resolving a sale the server rejected (retry / void / ship to home) ≈ Android's `ConflictResolverTest`.

import Foundation
import PaymentSDK
import Testing
@testable import POS

/// ≈ `ConflictResolverTest`.
@Suite struct ConflictResolverTests {
    private func conflictSale(_ f: RepoFixture, method: PaymentMethod = .cardTerminal, reference: String? = "pi_1") async throws -> Transaction {
        let draft = try await f.paidSale([CartLine(product: Catalog.hotDog, quantity: 2)], method: method,
                                         payment: .approved(reference: reference, cardLast4: nil))
        try await f.dao.markRejected(id: draft.id, status: .conflict, reason: "INVENTORY_EXHAUSTED", conflictBarcode: Catalog.hotDog.barcode)
        return try #require(try await f.dao.record(id: draft.id)).toDomain()
    }

    @Test func `void refunds with a refund-scoped idempotency key, then voids`() async throws {
        let f = try RepoFixture()
        let payments = FakePaymentProcessor()
        let tx = try await conflictSale(f)
        let key = try #require(try await f.repository.idempotencyKeyOf(id: tx.id))
        #expect(try await ConflictResolver(repository: f.repository, payments: payments).voidAndRefund(tx) == .refunded(reference: "re_test"))
        let refund = try #require(payments.refunds.value.first)
        #expect(refund.0 == .cardTerminal && refund.1 == "pi_1" && refund.2 == 1198 && refund.3 == "\(key):refund")
        #expect(try await f.dao.record(id: tx.id)?.status == .voided)
    }

    @Test func `failed refund leaves the sale in conflict`() async throws {
        let f = try RepoFixture()
        let payments = FakePaymentProcessor()
        payments.refundResult.set(.error(message: "Refund failed (500)"))
        let tx = try await conflictSale(f)
        #expect(try await ConflictResolver(repository: f.repository, payments: payments).voidAndRefund(tx) == .error(message: "Refund failed (500)"))
        #expect(try await f.dao.record(id: tx.id)?.status == .conflict)
        #expect(try await f.dao.events(id: tx.id).last?.type == "REFUND_FAILED")
    }

    @Test func `manager override requeues and schedules a sync`() async throws {
        let f = try RepoFixture()
        let tx = try await conflictSale(f)
        let before = f.scheduler.requests
        try await ConflictResolver(repository: f.repository, payments: FakePaymentProcessor()).managerOverride(tx)
        #expect(try await f.dao.record(id: tx.id)?.status == .pending)
        #expect(f.scheduler.requests == before + 1)
    }

    @Test func `ship to home closes the conflict`() async throws {
        let f = try RepoFixture()
        let tx = try await conflictSale(f)
        try await ConflictResolver(repository: f.repository, payments: FakePaymentProcessor()).shipToHome(tx)
        #expect(try await f.dao.record(id: tx.id)?.status == .shipToHome)
    }

    @Test(arguments: SyncStatus.allCases.filter { $0 != .conflict })
    func `given every non-conflict status when voiding then it is rejected`(status: SyncStatus) async throws {
        let f = try RepoFixture()
        let payments = FakePaymentProcessor()
        let tx = Transaction(id: "x", lines: [], totalCents: 1, createdAtMillis: 0, status: status, serverReference: nil)
        await #expect(throws: ConflictResolverError.notInConflict) {
            try await ConflictResolver(repository: f.repository, payments: payments).voidAndRefund(tx)
        }
        #expect(payments.refunds.value.isEmpty)
    }

    @Test func `given the sale has no stored key when voiding then it fails before any refund`() async throws {
        let f = try RepoFixture()
        let payments = FakePaymentProcessor()
        let tx = Transaction(id: "missing", lines: [], totalCents: 1, createdAtMillis: 0, status: .conflict, serverReference: nil)
        await #expect(throws: ConflictResolverError.unknownSale) {
            try await ConflictResolver(repository: f.repository, payments: payments).voidAndRefund(tx)
        }
        #expect(payments.refunds.value.isEmpty)
    }

    @Test func `given a cash conflict when voiding then the cash method and null reference are passed through`() async throws {
        let f = try RepoFixture()
        let payments = FakePaymentProcessor()
        let tx = try await conflictSale(f, method: .cash, reference: nil)
        _ = try await ConflictResolver(repository: f.repository, payments: payments).voidAndRefund(tx)
        #expect(payments.refunds.value.first?.0 == .cash && payments.refunds.value.first?.1 == nil)
    }
}
