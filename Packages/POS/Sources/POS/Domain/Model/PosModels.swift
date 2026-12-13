import Foundation

// Money stays in cents end to end (`Int64` ≈ `Long`): no `Double` rounding on totals.

/// One thing the shop sells. ≈ Android's `data class Product`.
/// `struct` + `Hashable` ≈ a `data class` (value type with `equals`/`hashCode`).
struct Product: Sendable, Hashable {
    let barcode: String
    let name: String
    let priceCents: Int64
}

/// A product and how many of it are in the cart. ≈ `data class CartLine`.
struct CartLine: Sendable, Hashable {
    let product: Product
    var quantity: Int

    /// Computed property ≈ `val lineTotalCents: Long get() = ...`. `Int64(quantity)` widens before multiplying,
    /// so a huge quantity can't overflow.
    var lineTotalCents: Int64 { product.priceCents * Int64(quantity) }
}

/// Where a sale is in its life. ≈ `enum class SyncStatus`. The `String` raw values are exactly Android's names,
/// so they're also what's stored in the database (≈ Room storing the enum name).
///
/// AWAITING_PAYMENT -- row written before the charge, so a crash mid-payment still leaves a record to reconcile.
/// PENDING      -- paid, saved locally, waiting for the sync worker.
/// SYNCED       -- backend accepted it.
/// CONFLICT     -- backend rejected on business rules (e.g. stock sold elsewhere while we were offline).
///                 Retrying won't help; a person has to resolve it.
/// FAILED       -- any other non-retryable rejection, incl. an offline card that declined once forwarded.
/// VOIDED       -- reversed after a conflict, payment refunded. Kept for audit.
/// SHIP_TO_HOME -- conflict resolved by fulfilling from the distribution center instead.
enum SyncStatus: String, CaseIterable, Sendable {
    case awaitingPayment = "AWAITING_PAYMENT"
    case pending = "PENDING"
    case synced = "SYNCED"
    case conflict = "CONFLICT"
    case failed = "FAILED"
    case voided = "VOIDED"
    case shipToHome = "SHIP_TO_HOME"

    /// "SHIP TO HOME" ≈ `status.name.replace('_', ' ')`.
    var displayName: String { rawValue.replacingOccurrences(of: "_", with: " ") }
}

/// How the customer pays. ≈ `enum class PaymentMethod(val label, val requiresNetwork)`.
/// **`CaseIterable`** gives `PaymentMethod.allCases` ≈ `PaymentMethod.entries`.
enum PaymentMethod: String, CaseIterable, Sendable {
    case cash = "CASH"
    /// Stripe Terminal-style card-present. Can authorize offline and forward later.
    case cardTerminal = "CARD_TERMINAL"
    /// Stripe PaymentSheet-style card-not-present.
    case stripeOnline = "STRIPE_ONLINE"
    case paypal = "PAYPAL"
    /// In-house PaymentSDK: card entry happens in the SDK's own screen, never in the POS.
    case paymentSDK = "PAYMENT_SDK"

    var label: String {
        switch self {
        case .cash: "Cash"
        case .cardTerminal: "Card (terminal)"
        case .stripeOnline: "Stripe online"
        case .paypal: "PayPal"
        case .paymentSDK: "PaymentSDK"
        }
    }

    var requiresNetwork: Bool {
        switch self {
        case .cash, .cardTerminal: false
        case .stripeOnline, .paypal, .paymentSDK: true
        }
    }
}

/// ≈ `enum class PaymentStatus`.
enum PaymentStatus: String, Sendable {
    case none = "NONE"
    case approved = "APPROVED"
    case storedOffline = "STORED_OFFLINE"
    case declined = "DECLINED"
    case refunded = "REFUNDED"
}

/// Stripe's published test numbers, so the same scenarios work against the real sandbox. ≈ `enum class TestCard`.
enum TestCard: CaseIterable, Sendable {
    case visaSuccess, genericDecline, insufficientFunds

    var number: String {
        switch self {
        case .visaSuccess: "4242424242424242"
        case .genericDecline: "4000000000000002"
        case .insufficientFunds: "4000000000009995"
        }
    }

    var label: String {
        switch self {
        case .visaSuccess: "4242 approves"
        case .genericDecline: "0002 declines"
        case .insufficientFunds: "9995 no funds"
        }
    }

    var last4: String { String(number.suffix(4)) }
}

/// A saved sale, as the rest of the app sees it. ≈ `data class Transaction`.
/// **`Identifiable`** (has `id`) so SwiftUI lists can tell rows apart ≈ `key = { it.id }` in LazyColumn.
struct Transaction: Sendable, Equatable, Identifiable {
    let id: String
    let lines: [CartLine]
    let totalCents: Int64
    let createdAtMillis: Int64
    let status: SyncStatus
    let serverReference: String?
    var statusReason: String? = nil
    var conflictBarcode: String? = nil
    var paymentMethod: PaymentMethod = .cash
    var paymentStatus: PaymentStatus = .none
    var paymentReference: String? = nil
    var cardLast4: String? = nil
    var managerOverride = false

    /// The name of the item that caused a stock conflict ≈ `lines.find { ... }?.product?.name`.
    var conflictItemName: String? {
        lines.first { $0.product.barcode == conflictBarcode }?.product.name
    }
}

/// One line of a sale's timeline. ≈ `data class TransactionEvent`.
struct TransactionEvent: Sendable, Equatable {
    let atMillis: Int64
    let type: String
    let detail: String?
}

extension Int64 {
    /// 1798 → "$17.98" ≈ Android's `fun Long.formatCents()`. Integer maths only, never `Double`.
    func formatCents() -> String {
        String(format: "$%lld.%02lld", self / 100, self % 100)
    }
}

/// Milliseconds since 1970 ≈ `System.currentTimeMillis()`.
func currentTimeMillis() -> Int64 {
    Int64(Date().timeIntervalSince1970 * 1000)
}
