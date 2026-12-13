import Foundation
import SwiftData

/// Every database read and write for POS sales ≈ Android's Room `@Dao abstract class TransactionDao`.
///
/// **`@ModelActor`** turns this into an **`actor`** with its own **`modelContext`** (≈ a Room DAO whose calls all run
/// on one background thread): one caller at a time, so the SwiftData objects inside are never shared between threads.
/// Callers `await` each method ≈ calling a `suspend` DAO function.
@ModelActor
actor TransactionDao {

    /// Bumped after every write. Observers re-read when it changes ≈ Room's invalidation tracker behind `Flow` queries.
    /// `nonisolated` = readable without `await` (it's thread-safe on its own).
    nonisolated let changes = StateStream<Int>(0)

    private var nextEventSequence: Int64?

    // MARK: - Writes

    /// Header + lines + CREATED event, saved together or not at all ≈ `@Transaction insertSale(...)`.
    /// One `modelContext.save()` = one database transaction: the worker never sees a sale with no items.
    func insertSale(_ header: TransactionEntityInput, lines: [TransactionLineRecord], atMillis: Int64) throws {
        let entity = TransactionEntity(
            id: header.id,
            idempotencyKey: header.idempotencyKey,
            totalCents: header.totalCents,
            createdAtMillis: header.createdAtMillis,
            status: header.status,
            paymentMethod: header.paymentMethod
        )
        modelContext.insert(entity) // ≈ @Insert
        for (position, line) in lines.enumerated() {
            let lineEntity = TransactionLineEntity(
                position: position, barcode: line.barcode, name: line.name,
                unitPriceCents: line.unitPriceCents, quantity: line.quantity
            )
            lineEntity.transaction = entity
            modelContext.insert(lineEntity)
        }
        addEvent(to: entity, type: "CREATED", detail: header.paymentMethod.label, atMillis: atMillis)
        try saveAndNotify()
    }

    func insertEvent(transactionId: String, type: String, detail: String?, atMillis: Int64) throws {
        guard let entity = try fetch(transactionId) else { return }
        addEvent(to: entity, type: type, detail: detail, atMillis: atMillis)
        try saveAndNotify()
    }

    /// ≈ `UPDATE ... SET status = 'PENDING', paymentStatus = ... WHERE id = :id AND status = 'AWAITING_PAYMENT'`.
    func markPaid(id: String, paymentStatus: PaymentStatus, reference: String?, last4: String?, offlineToken: String?) throws {
        try update(id, onlyIf: .awaitingPayment) {
            $0.statusRaw = SyncStatus.pending.rawValue
            $0.paymentStatusRaw = paymentStatus.rawValue
            $0.paymentReference = reference
            $0.cardLast4 = last4
            $0.offlinePaymentToken = offlineToken
        }
    }

    func markOfflinePaymentForwarded(id: String, reference: String) throws {
        try update(id) {
            $0.paymentStatusRaw = PaymentStatus.approved.rawValue
            $0.paymentReference = reference
            $0.offlinePaymentToken = nil
        }
    }

    /// ≈ `DELETE FROM pos_transactions WHERE id = :id AND status = 'AWAITING_PAYMENT'`. Lines and events go with it (cascade).
    func deleteDraft(id: String) throws {
        guard let entity = try fetch(id), entity.statusRaw == SyncStatus.awaitingPayment.rawValue else { return }
        modelContext.delete(entity)
        try saveAndNotify()
    }

    func markSynced(id: String, serverReference: String) throws {
        try update(id) {
            $0.statusRaw = SyncStatus.synced.rawValue
            $0.serverReference = serverReference
        }
    }

    func markRejected(id: String, status: SyncStatus, reason: String, conflictBarcode: String?) throws {
        try update(id) {
            $0.statusRaw = status.rawValue
            $0.statusReason = reason
            $0.conflictBarcode = conflictBarcode
        }
    }

    func setPaymentStatus(id: String, paymentStatus: PaymentStatus) throws {
        try update(id) { $0.paymentStatusRaw = paymentStatus.rawValue }
    }

    /// Guarded on CONFLICT -- never touch a sale that already synced or is still in flight. Returns rows changed (0 or 1).
    @discardableResult // ≈ ignoring an Int return value without a warning
    func markVoided(id: String) throws -> Int {
        try update(id, onlyIf: .conflict) {
            $0.statusRaw = SyncStatus.voided.rawValue
            $0.paymentStatusRaw = PaymentStatus.refunded.rawValue
        }
    }

    @discardableResult
    func requeueWithOverride(id: String) throws -> Int {
        try update(id, onlyIf: .conflict) {
            $0.statusRaw = SyncStatus.pending.rawValue
            $0.managerOverride = true
            $0.statusReason = nil
            $0.conflictBarcode = nil
        }
    }

    @discardableResult
    func markShipToHome(id: String) throws -> Int {
        try update(id, onlyIf: .conflict) { $0.statusRaw = SyncStatus.shipToHome.rawValue }
    }

    /// ≈ `DELETE FROM pos_transactions WHERE status = 'SYNCED'`. Returns how many were removed.
    func deleteSynced() throws -> Int {
        let synced = SyncStatus.synced.rawValue
        let rows = try modelContext.fetch(FetchDescriptor<TransactionEntity>(predicate: #Predicate { $0.statusRaw == synced }))
        rows.forEach { modelContext.delete($0) }
        try saveAndNotify()
        return rows.count
    }

    // MARK: - Reads

    func idempotencyKeyOf(id: String) throws -> String? {
        try fetch(id)?.idempotencyKey
    }

    /// ≈ `SELECT * FROM pos_transactions WHERE status = :status ORDER BY createdAtMillis`.
    func getByStatus(_ status: SyncStatus) throws -> [TransactionRecord] {
        let raw = status.rawValue
        // **`#Predicate`** ≈ a Room `WHERE` clause, written in Swift and checked by the compiler.
        // **`FetchDescriptor`** ≈ the whole `@Query`: filter + sort order.
        let descriptor = FetchDescriptor<TransactionEntity>(
            predicate: #Predicate { $0.statusRaw == raw },
            sortBy: [SortDescriptor(\.createdAtMillis)]
        )
        return try modelContext.fetch(descriptor).map { $0.toRecord() }
    }

    func record(id: String) throws -> TransactionRecord? {
        try fetch(id)?.toRecord()
    }

    /// Newest first ≈ `ORDER BY createdAtMillis DESC`.
    func all() throws -> [TransactionRecord] {
        let descriptor = FetchDescriptor<TransactionEntity>(sortBy: [SortDescriptor(\.createdAtMillis, order: .reverse)])
        return try modelContext.fetch(descriptor).map { $0.toRecord() }
    }

    /// ≈ `SELECT * FROM pos_transaction_events WHERE transactionId = :id ORDER BY eventId`.
    func events(id: String) throws -> [TransactionEvent] {
        guard let entity = try fetch(id) else { return [] }
        return entity.events.sorted { $0.sequence < $1.sequence }
            .map { TransactionEvent(atMillis: $0.atMillis, type: $0.type, detail: $0.detail) }
    }

    /// ≈ `SELECT COUNT(*) FROM pos_transactions WHERE status IN (:statuses)`.
    func count(statuses: [SyncStatus]) throws -> Int {
        let raws = statuses.map(\.rawValue)
        return try modelContext.fetchCount(FetchDescriptor<TransactionEntity>(predicate: #Predicate { raws.contains($0.statusRaw) }))
    }

    // MARK: - Helpers

    private func fetch(_ id: String) throws -> TransactionEntity? {
        var descriptor = FetchDescriptor<TransactionEntity>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    /// Changes one row if it exists (and, when `onlyIf` is given, only if it has that status) ≈ a guarded `UPDATE`.
    /// Returns the number of rows changed, like Room's `@Query` UPDATE returning `Int`.
    @discardableResult
    private func update(_ id: String, onlyIf status: SyncStatus? = nil, _ change: (TransactionEntity) -> Void) throws -> Int {
        guard let entity = try fetch(id) else { return 0 }
        if let status, entity.statusRaw != status.rawValue { return 0 }
        change(entity)
        try saveAndNotify()
        return 1
    }

    private func addEvent(to entity: TransactionEntity, type: String, detail: String?, atMillis: Int64) {
        let sequence = nextSequence()
        let event = TransactionEventEntity(sequence: sequence, atMillis: atMillis, type: type, detail: detail)
        event.transaction = entity
        modelContext.insert(event)
    }

    private func nextSequence() -> Int64 {
        if nextEventSequence == nil {
            var descriptor = FetchDescriptor<TransactionEventEntity>(sortBy: [SortDescriptor(\.sequence, order: .reverse)])
            descriptor.fetchLimit = 1
            nextEventSequence = ((try? modelContext.fetch(descriptor).first?.sequence) ?? 0) + 1
        }
        defer { nextEventSequence! += 1 }
        return nextEventSequence!
    }

    /// **`modelContext.save()`** commits everything since the last save in one go ≈ the end of a Room `@Transaction`.
    private func saveAndNotify() throws {
        try modelContext.save()
        changes.update { $0 += 1 }
    }
}

/// The header fields needed to insert a sale (plain values, safe to pass into the actor).
struct TransactionEntityInput: Sendable {
    let id: String
    let idempotencyKey: String
    let totalCents: Int64
    let createdAtMillis: Int64
    let status: SyncStatus
    let paymentMethod: PaymentMethod
}
