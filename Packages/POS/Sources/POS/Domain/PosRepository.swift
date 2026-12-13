/// A sale saved before charging. ≈ `data class SaleDraft`.
struct SaleDraft: Sendable, Equatable {
    let id: String
    let idempotencyKey: String
    let totalCents: Int64
}

/// What the POS needs from storage + sync. ≈ Android's `interface PosRepository`.
/// `async throws` ≈ a `suspend fun` that can throw. `AsyncStream<T>` ≈ `Flow<T>`.
protocol PosRepository: Sendable {
    /// Written before charging. Status AWAITING_PAYMENT -- the worker ignores it.
    func createDraft(lines: [CartLine], method: PaymentMethod) async throws -> SaleDraft

    /// Payment went through: flip to PENDING and schedule a sync. Never touches the network.
    func completePayment(id: String, payment: PaymentResult) async throws

    /// Declined/cancelled before any money moved -- nothing worth keeping.
    func discardDraft(id: String, reason: String) async throws

    func observeTransaction(id: String) -> AsyncStream<Transaction?>
    func observeEvents(id: String) -> AsyncStream<[TransactionEvent]>
    func observeAll() -> AsyncStream<[Transaction]>
    func observePendingCount() -> AsyncStream<Int>
    func observeNeedsAttentionCount() -> AsyncStream<Int>

    func idempotencyKeyOf(id: String) async throws -> String?
    func markRefundedAndVoided(id: String, refundReference: String) async throws
    func requeueWithManagerOverride(id: String) async throws
    func markShipToHome(id: String) async throws
    func logEvent(id: String, type: String, detail: String?) async throws

    /// Picks up anything left PENDING by a killed app or a sync that gave up. Not `async`: it only asks the scheduler.
    func syncPending()

    func pruneSynced() async throws -> Int
}
