// DOMAIN: the POS models (cart lines, totals, statuses, test cards) ≈ Android's `PosModelsTest`.

import Foundation
import Testing
@testable import POS

@Suite struct PosModelsTests {
    /// ≈ `status.name.replace('_', ' ')` on Android: the text the receipt and list show.
    @Test func `status display names replace underscores with spaces`() {
        #expect(SyncStatus.shipToHome.displayName == "SHIP TO HOME")
        #expect(SyncStatus.pending.displayName == "PENDING")
    }

    /// The sandbox cards must match the Android README exactly (number and chip label).
    @Test(arguments: [(TestCard.visaSuccess, "4242424242424242", "4242 approves"),
                      (.genericDecline, "4000000000000002", "0002 declines"),
                      (.insufficientFunds, "4000000000009995", "9995 no funds")])
    func `test cards have the README numbers and labels`(card: TestCard, number: String, label: String) {
        #expect(card.number == number && card.label == label)
    }

    @Test func `given a cart line then line total is unit price times quantity`() {
        #expect(CartLine(product: Catalog.popcorn, quantity: 3).lineTotalCents == 2697)
    }

    @Test func `given a huge quantity then the line total does not overflow int`() {
        #expect(CartLine(product: Catalog.popcorn, quantity: Int(Int32.max)).lineTotalCents == 899 * Int64(Int32.max))
    }

    @Test func `given cents then formatting pads to two decimals`() {
        #expect(Int64(1798).formatCents() == "$17.98")
        #expect(Int64(5).formatCents() == "$0.05")
        #expect(Int64(100).formatCents() == "$1.00")
    }

    @Test func `given summed cents then there is no floating point drift`() {
        let total = Array(repeating: Int64(10), count: 3).reduce(0, +)
        #expect(total.formatCents() == "$0.30")
    }

    @Test func `given a conflict barcode in the lines then the item name is found`() {
        let tx = Transaction(id: "1", lines: [CartLine(product: Catalog.hotDog, quantity: 1)], totalCents: 599, createdAtMillis: 0,
                             status: .conflict, serverReference: nil, conflictBarcode: Catalog.hotDog.barcode)
        #expect(tx.conflictItemName == "Hot Dog")
    }

    @Test func `given no conflict barcode or one not in the lines then the item name is null`() {
        var tx = Transaction(id: "1", lines: [CartLine(product: Catalog.hotDog, quantity: 1)], totalCents: 599, createdAtMillis: 0, status: .conflict, serverReference: nil)
        #expect(tx.conflictItemName == nil)
        tx.conflictBarcode = "999999999999"
        #expect(tx.conflictItemName == nil)
    }

    @Test func `given a new transaction then payment defaults to cash with nothing recorded`() {
        let tx = Transaction(id: "1", lines: [], totalCents: 0, createdAtMillis: 0, status: .pending, serverReference: nil)
        #expect(tx.paymentMethod == .cash && tx.paymentStatus == .none && tx.paymentReference == nil && tx.cardLast4 == nil)
    }

    @Test func `given payment methods then only stripe online, paypal and payment sdk need the network`() {
        #expect(PaymentMethod.allCases.filter(\.requiresNetwork) == [.stripeOnline, .paypal, .paymentSDK])
    }

    @Test func `given stripe test cards then last4 matches the published numbers`() {
        #expect(TestCard.allCases.map(\.last4) == ["4242", "0002", "9995"])
    }

    @Test func `given a payment request then it defaults to the success card`() {
        #expect(PaymentRequest(saleId: "s", idempotencyKey: "k", amountCents: 1, method: .cash).testCard == .visaSuccess)
    }

    @Test func `given an empty ui state then totals are zero`() {
        #expect(PosUiState().totalCents == 0 && PosUiState().itemCount == 0)
    }

    @Test func `given a ui state with lines then totals and item count sum the cart`() {
        let state = PosUiState(cart: [CartLine(product: Catalog.popcorn, quantity: 2), CartLine(product: Catalog.soda, quantity: 1)])
        #expect(state.totalCents == 2297 && state.itemCount == 3)
    }

    @Test func `given offline then only methods that work without a network are available`() {
        let state = PosUiState(isOnline: false)
        #expect(PaymentMethod.allCases.filter(state.isAvailable) == [.cash, .cardTerminal])
    }
}
