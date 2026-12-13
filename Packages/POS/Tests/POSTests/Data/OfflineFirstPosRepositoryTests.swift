// DATA › Repository: offline-first sales over a real in-memory database ≈ Android's `OfflineFirstPosRepositoryTest`
// (Robolectric + in-memory Room). A sale is saved locally first, then synced.

import Foundation
import Testing
@testable import POS

/// ≈ Android's `OfflineFirstPosRepositoryTest` (Robolectric + in-memory Room → here, in-memory SwiftData).
@Suite struct OfflineFirstPosRepositoryTests {
    let lines = [CartLine(product: Catalog.popcorn, quantity: 2), CartLine(product: Catalog.soda, quantity: 1)]

    @Test func `given an empty cart when creating a draft then it is rejected`() async throws {
        let f = try RepoFixture()
        // `#expect(throws:)` ≈ `assertThrows<IllegalArgumentException> { }`.
        await #expect(throws: PosRepositoryError.emptyCart) { try await f.repository.createDraft(lines: [], method: .cash) }
    }

    @Test func `given a cart when a draft is created then header lines and created event are saved`() async throws {
        let f = try RepoFixture()
        let draft = try await f.repository.createDraft(lines: lines, method: .cardTerminal)
        let record = try #require(try await f.dao.record(id: draft.id)) // `#require` ≈ `checkNotNull` that fails the test
        #expect(record.status == .awaitingPayment)
        #expect(record.totalCents == 2297 && draft.totalCents == 2297)
        #expect(record.lines.map(\.name) == ["Popcorn (L)", "Soda (M)"])
        #expect(try await f.dao.events(id: draft.id).map(\.type) == ["CREATED"])
        #expect(try await f.dao.events(id: draft.id).first?.detail == "Card (terminal)")
    }

    @Test func `given a draft then no sync is scheduled before payment`() async throws {
        let f = try RepoFixture()
        _ = try await f.repository.createDraft(lines: lines, method: .cash)
        #expect(f.scheduler.requests == 0)
    }

    @Test func `given a draft then the idempotency key is a stored v4 uuid separate from the id`() async throws {
        let f = try RepoFixture()
        let draft = try await f.repository.createDraft(lines: lines, method: .cash)
        let uuid = try #require(UUID(uuidString: draft.idempotencyKey))
        #expect(uuid.uuidString.lowercased() == draft.idempotencyKey)
        #expect(Array(draft.idempotencyKey)[14] == "4") // version nibble
        #expect(draft.idempotencyKey != draft.id)
        #expect(try await f.repository.idempotencyKeyOf(id: draft.id) == draft.idempotencyKey)
    }

    @Test func `given two sales then each gets its own id and key`() async throws {
        let f = try RepoFixture()
        let a = try await f.repository.createDraft(lines: lines, method: .cash)
        let b = try await f.repository.createDraft(lines: lines, method: .cash)
        #expect(a.id != b.id && a.idempotencyKey != b.idempotencyKey)
    }

    @Test func `given an unknown id then the idempotency key is null`() async throws {
        #expect(try await RepoFixture().repository.idempotencyKeyOf(id: "nope") == nil)
    }

    @Test func `given an approved payment then the sale goes pending and a sync is requested`() async throws {
        let f = try RepoFixture()
        let draft = try await f.paidSale(lines, method: .cardTerminal, payment: .approved(reference: "pi_1", cardLast4: "4242"))
        let record = try #require(try await f.dao.record(id: draft.id))
        #expect(record.status == .pending && record.paymentStatus == .approved)
        #expect(record.paymentReference == "pi_1" && record.cardLast4 == "4242")
        #expect(f.scheduler.requests == 1)
        #expect(try await f.dao.events(id: draft.id).map(\.type) == ["CREATED", "PAYMENT_APPROVED"])
    }

    @Test func `given an offline card auth then it is stored offline with its token kept for the worker`() async throws {
        let f = try RepoFixture()
        let draft = try await f.paidSale(lines, method: .cardTerminal,
                                         payment: .approved(reference: nil, cardLast4: "4242", storedOffline: true, offlineToken: "4242424242424242"))
        let record = try #require(try await f.dao.record(id: draft.id))
        #expect(record.paymentStatus == .storedOffline && record.offlinePaymentToken == "4242424242424242")
        #expect(try await f.dao.events(id: draft.id).last?.type == "PAYMENT_STORED_OFFLINE")
        #expect(try await f.dao.events(id: draft.id).last?.detail == "···4242")
    }

    @Test func `given a sale already synced when payment completes again then the status is not reset`() async throws {
        let f = try RepoFixture()
        let draft = try await f.paidSale(lines)
        try await f.dao.markSynced(id: draft.id, serverReference: "TXN-1")
        try await f.repository.completePayment(id: draft.id, payment: .approved(reference: "x", cardLast4: nil))
        #expect(try await f.dao.record(id: draft.id)?.status == .synced)
    }

    @Test func `given a declined draft when discarded then the header lines and events are gone`() async throws {
        let f = try RepoFixture()
        let draft = try await f.repository.createDraft(lines: lines, method: .cash)
        try await f.repository.discardDraft(id: draft.id, reason: "Declined")
        #expect(try await f.dao.record(id: draft.id) == nil)
        #expect(try await f.dao.events(id: draft.id).isEmpty)
    }

    @Test func `given a paid sale when discard is called then the sale is kept`() async throws {
        let f = try RepoFixture()
        let draft = try await f.paidSale(lines)
        try await f.repository.discardDraft(id: draft.id, reason: "x")
        #expect(try await f.dao.record(id: draft.id) != nil)
    }

    @Test func `given sales in every state then pending and attention counts are right`() async throws {
        let f = try RepoFixture()
        _ = try await f.repository.createDraft(lines: lines, method: .cash)        // awaiting payment
        _ = try await f.paidSale(lines)                                             // pending
        let conflict = try await f.paidSale(lines)
        try await f.dao.markRejected(id: conflict.id, status: .conflict, reason: "INVENTORY_EXHAUSTED", conflictBarcode: nil)
        let failed = try await f.paidSale(lines)
        try await f.dao.markRejected(id: failed.id, status: .failed, reason: "HTTP_400", conflictBarcode: nil)
        #expect(await f.repository.observePendingCount().firstValue() == 1)
        #expect(await f.repository.observeNeedsAttentionCount().firstValue() == 3)
    }

    @Test func `given sales at different times then observe all is newest first`() async throws {
        let time = StateStream<Int64>(1_000)
        let f = try RepoFixture(clock: { time.value })
        let old = try await f.paidSale(lines)
        time.set(2_000)
        let new = try await f.paidSale(lines)
        #expect(await f.repository.observeAll().firstValue()?.map(\.id) == [new.id, old.id])
    }

    @Test func `given a conflict when refunded and voided then it is voided refunded and logged`() async throws {
        let f = try RepoFixture()
        let draft = try await f.paidSale(lines)
        try await f.dao.markRejected(id: draft.id, status: .conflict, reason: "INVENTORY_EXHAUSTED", conflictBarcode: nil)
        try await f.repository.markRefundedAndVoided(id: draft.id, refundReference: "re_1")
        let record = try #require(try await f.dao.record(id: draft.id))
        #expect(record.status == .voided && record.paymentStatus == .refunded)
        #expect(try await f.dao.events(id: draft.id).last?.type == "VOIDED_AND_REFUNDED")
    }

    @Test func `given a sale not in conflict then void override and ship to home all no-op without events`() async throws {
        let f = try RepoFixture()
        let draft = try await f.paidSale(lines)
        let before = try await f.dao.events(id: draft.id)
        try await f.repository.markRefundedAndVoided(id: draft.id, refundReference: "re")
        try await f.repository.requeueWithManagerOverride(id: draft.id)
        try await f.repository.markShipToHome(id: draft.id)
        #expect(try await f.dao.record(id: draft.id)?.status == .pending)
        #expect(try await f.dao.events(id: draft.id) == before)
    }

    @Test func `given a conflict when manager override is applied then it is pending again with the reason cleared`() async throws {
        let f = try RepoFixture()
        let draft = try await f.paidSale(lines)
        try await f.dao.markRejected(id: draft.id, status: .conflict, reason: "INVENTORY_EXHAUSTED", conflictBarcode: "x")
        try await f.repository.requeueWithManagerOverride(id: draft.id)
        let record = try #require(try await f.dao.record(id: draft.id))
        #expect(record.status == .pending && record.managerOverride && record.statusReason == nil && record.conflictBarcode == nil)
        #expect(try await f.dao.events(id: draft.id).last?.type == "MANAGER_OVERRIDE")
    }

    @Test func `given a conflict when shipped to home then it closes and is logged`() async throws {
        let f = try RepoFixture()
        let draft = try await f.paidSale(lines)
        try await f.dao.markRejected(id: draft.id, status: .conflict, reason: "INVENTORY_EXHAUSTED", conflictBarcode: nil)
        try await f.repository.markShipToHome(id: draft.id)
        #expect(try await f.dao.record(id: draft.id)?.status == .shipToHome)
        #expect(try await f.dao.events(id: draft.id).last?.type == "SHIP_TO_HOME")
    }

    @Test func `given a conflict row then reason and barcode survive the round trip`() async throws {
        let f = try RepoFixture()
        let draft = try await f.paidSale([CartLine(product: Catalog.hotDog, quantity: 1)])
        try await f.dao.markRejected(id: draft.id, status: .conflict, reason: "INVENTORY_EXHAUSTED", conflictBarcode: Catalog.hotDog.barcode)
        let tx = try #require(await f.repository.observeTransaction(id: draft.id).firstValue() ?? nil)
        #expect(tx.statusReason == "INVENTORY_EXHAUSTED" && tx.conflictItemName == "Hot Dog")
    }

    @Test func `given synced and unsynced sales when pruning then only synced rows and their children go`() async throws {
        let f = try RepoFixture()
        let synced = try await f.paidSale(lines)
        try await f.dao.markSynced(id: synced.id, serverReference: "TXN")
        let pending = try await f.paidSale(lines)
        #expect(try await f.repository.pruneSynced() == 1)
        #expect(try await f.dao.record(id: synced.id) == nil)
        #expect(try await f.dao.events(id: synced.id).isEmpty)
        #expect(try await f.dao.record(id: pending.id) != nil)
    }

    @Test func `given sync pending is called then it goes straight to the scheduler`() throws {
        let f = try RepoFixture()
        f.repository.syncPending()
        #expect(f.scheduler.requests == 1)
    }

    @Test func `given a logged event then it is appended in order with its detail`() async throws {
        let f = try RepoFixture()
        let draft = try await f.paidSale(lines)
        try await f.repository.logEvent(id: draft.id, type: "NOTE", detail: "hello")
        let last = try #require(try await f.dao.events(id: draft.id).last)
        #expect(last.type == "NOTE" && last.detail == "hello")
    }

    @Test func `given a pending sale when status changes then the observed flow emits the update`() async throws {
        let f = try RepoFixture()
        let draft = try await f.paidSale(lines)
        // Reading an `AsyncStream` with an iterator ≈ Turbine's `test { awaitItem() }`.
        var updates = f.repository.observeTransaction(id: draft.id).makeAsyncIterator()
        #expect(await updates.next()??.status == .pending)
        try await f.dao.markSynced(id: draft.id, serverReference: "TXN-1")
        #expect(await updates.next()??.status == .synced)
    }
}
