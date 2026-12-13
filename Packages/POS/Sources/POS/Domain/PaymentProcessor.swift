/// The only payment seam checkout knows about. Real Stripe Terminal / PaymentSheet / PayPal SDKs slot in behind this.
/// ≈ Android's `interface PaymentProcessor`.
protocol PaymentProcessor: Sendable {
    func authorize(_ request: PaymentRequest) async -> PaymentResult

    /// Sends a card auth that was taken offline. Can still decline.
    func forwardOffline(saleId: String, idempotencyKey: String, amountCents: Int64, token: String) async -> PaymentResult

    func refund(method: PaymentMethod, paymentReference: String?, amountCents: Int64, idempotencyKey: String) async -> RefundResult
}
