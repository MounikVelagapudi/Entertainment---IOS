/// Thrown when a resolution is tried on the wrong sale ≈ the `IllegalStateException` from `check(...)` / `error(...)`.
enum ConflictResolverError: Error, Equatable {
    case notInConflict
    case unknownSale
}

/// What an associate can do with a CONFLICT. The customer is usually gone with the goods,
/// so these are compensating actions, not rollbacks -- the original row always stays.
/// ≈ Android's `class ConflictResolver`.
struct ConflictResolver: Sendable {
    let repository: any PosRepository
    let payments: any PaymentProcessor

    /// Refund first; only void once the money is actually back.
    func voidAndRefund(_ transaction: Transaction) async throws -> RefundResult {
        guard transaction.status == .conflict else { throw ConflictResolverError.notInConflict } // ≈ `check(...)`
        guard let key = try await repository.idempotencyKeyOf(id: transaction.id) else {
            throw ConflictResolverError.unknownSale
        }

        let result = await payments.refund(
            method: transaction.paymentMethod,
            paymentReference: transaction.paymentReference,
            amountCents: transaction.totalCents,
            idempotencyKey: "\(key):refund"
        )
        switch result {
        case .refunded(let reference):
            try await repository.markRefundedAndVoided(id: transaction.id, refundReference: reference)
        case .error(let message):
            try await repository.logEvent(id: transaction.id, type: "REFUND_FAILED", detail: message)
        }
        return result
    }

    /// Stock physically found (endcap, back room) but central inventory says 0.
    func managerOverride(_ transaction: Transaction) async throws {
        try await repository.requeueWithManagerOverride(id: transaction.id)
        repository.syncPending()
    }

    /// Real version posts a fulfillment order; here it just closes the conflict.
    func shipToHome(_ transaction: Transaction) async throws {
        try await repository.markShipToHome(id: transaction.id)
    }
}
