/// Our own backend's payment endpoints. The app never decides what a sale costs: it sends item ids,
/// the backend prices them and creates the payment intent with its secret key.
/// ≈ Android's `interface MerchantBackend` (`suspend fun` ≈ `async throws`).
protocol MerchantBackend: Sendable {

    /// Only barcodes and quantities leave the app; the backend applies its own prices.
    func createPaymentSession(saleId: String, lines: [CartLine]) async throws -> PaymentSession

    /// Asked after checkout closes, so a sale is completed on the server's word, not the SDK's.
    func paymentStatus(saleId: String) async throws -> ServerPaymentStatus
}

/// ≈ Android's `class PaymentSession(val clientSecret: String, val amountCents: Long)`.
struct PaymentSession: Sendable, Equatable {
    let clientSecret: String
    let amountCents: Int64
}

/// The client secret lets anyone holding our publishable key pay this sale: keep it out of logs.
/// ≈ the overridden `toString()`. **`CustomReflectable`** also hides it from `dump()`.
extension PaymentSession: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    var description: String { "PaymentSession(amountCents=\(amountCents))" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: ["amountCents": amountCents]) }
}

/// ≈ Android's `sealed interface ServerPaymentStatus { Paid(...); NotPaid }`.
enum ServerPaymentStatus: Sendable, Equatable {
    case paid(transactionId: String, cardLast4: String?)
    case notPaid
}
