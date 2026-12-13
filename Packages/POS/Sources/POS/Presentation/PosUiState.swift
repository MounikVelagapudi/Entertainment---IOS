/// Everything the scanner and checkout screens draw. ≈ Android's `data class PosUiState`.
/// A `struct` with `var`s: changing one field makes a new value ≈ `state.copy(field = ...)`.
struct PosUiState: Equatable {
    var cart: [CartLine] = []
    var isScanning = false
    var scanMessage: String?
    var isOnline = true
    var paymentMethod: PaymentMethod = .cardTerminal
    var testCard: TestCard = .visaSuccess
    var isPaying = false
    var paymentError: String?
    /// PayPal's buyer-approval step -- a redirect/sheet in the real SDK.
    var awaitingPayPalApproval = false
    var pendingSyncCount = 0
    /// CONFLICT + FAILED + stuck AWAITING_PAYMENT -- sales a person has to look at.
    var needsAttentionCount = 0
    /// The screen opens PaymentSDK checkout for this draft while it's set; cleared when the sheet closes.
    var sdkCheckout: SdkCheckoutRequest?
    /// One-shot: set after a sale is saved, cleared once the screen has navigated.
    var navigateToReceipt: String?

    var totalCents: Int64 { cart.reduce(0) { $0 + $1.lineTotalCents } } // ≈ `cart.sumOf { it.lineTotalCents }`
    var itemCount: Int { cart.reduce(0) { $0 + $1.quantity } }

    func isAvailable(_ method: PaymentMethod) -> Bool { isOnline || !method.requiresNetwork }
}

/// ≈ `data class SdkCheckoutRequest(val saleId, val clientSecret)`. The amount isn't here: the SDK loads it
/// from the payment server, so the app can't change it.
struct SdkCheckoutRequest: Equatable, Sendable {
    let saleId: String
    let clientSecret: String
}

/// Keeps the client secret out of logs ≈ the overridden `toString()`.
extension SdkCheckoutRequest: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    var description: String { "SdkCheckoutRequest(saleId=\(saleId))" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: ["saleId": saleId]) }
}
