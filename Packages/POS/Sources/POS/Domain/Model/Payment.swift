/// What the POS asks its payment processor to charge. ≈ Android's POS `data class PaymentRequest`.
/// (Not the SDK's `PaymentRequest`: the SDK one is reached as `PaymentSDK::PaymentRequest`, see PaymentSdkResults.swift.)
struct PaymentRequest: Sendable, Equatable {
    let saleId: String
    /// Derived from the sale's key, so a retried charge can't double-authorize.
    let idempotencyKey: String
    let amountCents: Int64
    let method: PaymentMethod
    var testCard: TestCard = .visaSuccess
}

/// What the processor answered. ≈ `sealed interface PaymentResult` (an `enum` with associated values).
enum PaymentResult: Sendable, Equatable {
    /// - storedOffline / offlineToken: only for offline card auths -- what gets forwarded once online.
    ///   Stripe Terminal keeps this encrypted inside its SDK; we never see a card number in the real thing.
    case approved(reference: String?, cardLast4: String?, storedOffline: Bool = false, offlineToken: String? = nil)
    case declined(reason: String)
    case error(message: String)
}

/// ≈ `sealed interface RefundResult`.
enum RefundResult: Sendable, Equatable {
    case refunded(reference: String)
    case error(message: String)
}
