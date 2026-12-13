import Foundation

/// Asks for a background sync ≈ the part of Android's `PosSyncScheduler` the repository uses.
/// A protocol so tests can count calls without running real syncs.
protocol SyncScheduling: Sendable {
    func requestSync()
}

/// Saves sales locally first, syncs later. ≈ Android's `OfflineFirstPosRepository`.
struct OfflineFirstPosRepository: PosRepository {
    let dao: TransactionDao
    let syncScheduler: any SyncScheduling
    /// Injectable clock and id maker ≈ letting tests control time and UUIDs.
    var now: @Sendable () -> Int64 = { currentTimeMillis() }
    var newUUID: @Sendable () -> String = { UUID().uuidString.lowercased() }

    func createDraft(lines: [CartLine], method: PaymentMethod) async throws -> SaleDraft {
        // ≈ `require(lines.isNotEmpty()) { "Empty cart" }`, but as a thrown error the caller can handle.
        guard !lines.isEmpty else { throw PosRepositoryError.emptyCart }

        let header = TransactionEntityInput(
            id: newUUID(),
            // v4 UUID per sale, same as Stripe/Square/Adyen expect. Separate from the id so the key scheme can
            // change without touching the primary key. (Swift's `UUID()` is a random v4 UUID ≈ `UUID.randomUUID()`.)
            idempotencyKey: newUUID(),
            totalCents: lines.reduce(0) { $0 + $1.lineTotalCents }, // ≈ `sumOf { it.lineTotalCents }`
            createdAtMillis: now(),
            status: .awaitingPayment,
            paymentMethod: method
        )
        let lineRecords = lines.map {
            TransactionLineRecord(barcode: $0.product.barcode, name: $0.product.name, unitPriceCents: $0.product.priceCents, quantity: $0.quantity)
        }
        try await dao.insertSale(header, lines: lineRecords, atMillis: now())
        return SaleDraft(id: header.id, idempotencyKey: header.idempotencyKey, totalCents: header.totalCents)
    }

    func completePayment(id: String, payment: PaymentResult) async throws {
        guard case let .approved(reference, cardLast4, storedOffline, offlineToken) = payment else { return }
        try await dao.markPaid(
            id: id,
            paymentStatus: storedOffline ? .storedOffline : .approved,
            reference: reference,
            last4: cardLast4,
            offlineToken: offlineToken
        )
        try await logEvent(
            id: id,
            type: storedOffline ? "PAYMENT_STORED_OFFLINE" : "PAYMENT_APPROVED",
            detail: reference ?? cardLast4.map { "···\($0)" } // `.map` on an optional ≈ `?.let { }`
        )
        // Durable first, then schedule -- if we die in between, the next app open resyncs.
        syncScheduler.requestSync()
    }

    func discardDraft(id: String, reason: String) async throws {
        try await dao.deleteDraft(id: id)
    }

    func observeTransaction(id: String) -> AsyncStream<Transaction?> {
        observe { try await $0.record(id: id)?.toDomain() }
    }

    func observeEvents(id: String) -> AsyncStream<[TransactionEvent]> {
        observe { try await $0.events(id: id) }
    }

    func observeAll() -> AsyncStream<[Transaction]> {
        observe { try await $0.all().map { $0.toDomain() } }
    }

    func observePendingCount() -> AsyncStream<Int> {
        observe { try await $0.count(statuses: [.pending]) }
    }

    /// AWAITING_PAYMENT here means a crash mid-charge -- needs reconciling with the gateway.
    func observeNeedsAttentionCount() -> AsyncStream<Int> {
        observe { try await $0.count(statuses: [.conflict, .failed, .awaitingPayment]) }
    }

    func idempotencyKeyOf(id: String) async throws -> String? {
        try await dao.idempotencyKeyOf(id: id)
    }

    func markRefundedAndVoided(id: String, refundReference: String) async throws {
        if try await dao.markVoided(id: id) > 0 {
            try await logEvent(id: id, type: "VOIDED_AND_REFUNDED", detail: refundReference)
        }
    }

    func requeueWithManagerOverride(id: String) async throws {
        if try await dao.requeueWithOverride(id: id) > 0 {
            try await logEvent(id: id, type: "MANAGER_OVERRIDE", detail: "Requeued, stock check skipped")
        }
    }

    func markShipToHome(id: String) async throws {
        if try await dao.markShipToHome(id: id) > 0 {
            try await logEvent(id: id, type: "SHIP_TO_HOME", detail: "Fulfilled from DC")
        }
    }

    func logEvent(id: String, type: String, detail: String?) async throws {
        try await dao.insertEvent(transactionId: id, type: type, detail: detail, atMillis: now())
    }

    func syncPending() {
        syncScheduler.requestSync()
    }

    /// Manual for now; for real this'd be a periodic job with a retention window.
    func pruneSynced() async throws -> Int {
        try await dao.deleteSynced()
    }

    /// Re-runs `query` after every database change and emits the result when it differs from the last one
    /// ≈ a Room `Flow` query + `distinctUntilChanged()`. The work stops when the reader stops (task cancelled).
    private func observe<T: Sendable & Equatable>(
        _ query: @escaping @Sendable (TransactionDao) async throws -> T
    ) -> AsyncStream<T> {
        let dao = self.dao
        return AsyncStream { continuation in
            let task = Task {
                var last: T?
                for await _ in dao.changes.stream() {
                    guard let value = try? await query(dao) else { continue }
                    if value != last {
                        last = value
                        continuation.yield(value)
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

enum PosRepositoryError: Error, Equatable {
    case emptyCart
}
