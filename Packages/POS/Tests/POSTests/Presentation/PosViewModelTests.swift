// PRESENTATION: `PosViewModel` (scan → cart → pay → receipt, incl. the PaymentSDK flow) ≈ Android's `PosViewModelTest`.
// `@MainActor` ≈ `Dispatchers.setMain(testDispatcher)`: view models are main-thread only.

import Foundation
import PaymentSDK
import Testing
@testable import POS

/// ≈ Android's `PosViewModelTest`. **`@MainActor`** on the suite ≈ `Dispatchers.setMain(testDispatcher)`.
@MainActor
@Suite struct PosViewModelTests {
    let f: RepoFixture
    let payments = FakePaymentProcessor()
    let network = FakeNetworkMonitor()
    let backend = FakeMerchantBackend()

    init() throws { f = try RepoFixture() }

    private func viewModel(scan: String = "012345678905", repository: (any PosRepository)? = nil) -> PosViewModel {
        PosViewModel(scanner: FakeScanner(barcode: scan), catalog: ProductCatalog(), repository: repository ?? f.repository,
                     payments: payments, merchantBackend: backend, networkMonitor: network)
    }

    /// Adds products by manual entry (no scanner delay).
    private func fill(_ vm: PosViewModel, _ barcodes: String...) {
        barcodes.forEach(vm.onManualEntry)
    }

    @Test func `scanning a known barcode adds it to the cart`() async {
        let vm = viewModel()
        await vm.onScanClick()?.value
        #expect(vm.uiState.cart == [CartLine(product: Catalog.popcorn, quantity: 1)])
        #expect(vm.uiState.scanMessage == "Added Popcorn (L)")
        #expect(!vm.uiState.isScanning)
    }

    @Test func `scanning the same item twice bumps quantity instead of adding a row`() async {
        let vm = viewModel()
        await vm.onScanClick()?.value
        await vm.onScanClick()?.value
        #expect(vm.uiState.cart == [CartLine(product: Catalog.popcorn, quantity: 2)])
    }

    @Test func `unknown barcode leaves cart alone and reports it`() async {
        let vm = viewModel(scan: "000000000000")
        await vm.onScanClick()?.value
        #expect(vm.uiState.cart.isEmpty && vm.uiState.scanMessage == "Unknown item (000000000000)")
    }

    @Test func `given a scan in flight when scan is tapped again then the second tap is ignored`() {
        let vm = viewModel()
        #expect(vm.onScanClick() != nil)
        #expect(vm.onScanClick() == nil)
        #expect(vm.uiState.isScanning && vm.uiState.scanMessage == nil)
    }

    @Test func `manual entry goes through the same catalog lookup and blank is ignored`() {
        let vm = viewModel()
        vm.onManualEntry("   ")
        #expect(vm.uiState.cart.isEmpty && vm.uiState.scanMessage == nil)
        vm.onManualEntry(" 490000000016 ")
        #expect(vm.uiState.cart.first?.product == Catalog.hotDog)
    }

    @Test func `decrementing to zero removes the line and only that line changes`() {
        let vm = viewModel()
        fill(vm, Catalog.popcorn.barcode, Catalog.soda.barcode)
        vm.onIncrement(Catalog.soda.barcode)
        #expect(vm.uiState.cart.map(\.quantity) == [1, 2])
        vm.onDecrement(Catalog.popcorn.barcode)
        #expect(vm.uiState.cart == [CartLine(product: Catalog.soda, quantity: 2)])
        #expect(vm.uiState.totalCents == 998 && vm.uiState.itemCount == 2)
    }

    @Test func `given a barcode not in the cart when incremented or decremented then the cart is unchanged`() {
        let vm = viewModel()
        fill(vm, Catalog.popcorn.barcode)
        let before = vm.uiState.cart
        vm.onIncrement("nope"); vm.onDecrement("nope")
        #expect(vm.uiState.cart == before)
    }

    @Test func `approved payment flips the draft to pending and navigates to receipt`() async throws {
        let vm = viewModel()
        fill(vm, Catalog.popcorn.barcode)
        await vm.onPayClick()?.value
        let id = try #require(vm.uiState.navigateToReceipt)
        #expect(try await f.dao.record(id: id)?.status == .pending)
        #expect(vm.uiState.cart.isEmpty && !vm.uiState.isPaying && vm.uiState.scanMessage == nil)
        vm.onReceiptNavigated()
        #expect(vm.uiState.navigateToReceipt == nil)
    }

    @Test func `payment idempotency key is derived from the sale key`() async throws {
        let vm = viewModel()
        fill(vm, Catalog.popcorn.barcode)
        await vm.onPayClick()?.value
        let request = try #require(payments.authorized.value.first)
        let key = try #require(try await f.repository.idempotencyKeyOf(id: request.saleId))
        #expect(request.idempotencyKey == "\(key):pay")
        #expect(request.method == .cardTerminal && request.testCard == .visaSuccess && request.amountCents == 899)
    }

    @Test func `declined card discards the draft and keeps the cart`() async throws {
        payments.authorizeResult.set(.declined(reason: "generic_decline"))
        let vm = viewModel()
        fill(vm, Catalog.popcorn.barcode)
        await vm.onPayClick()?.value
        #expect(vm.uiState.paymentError == "Declined: generic_decline")
        #expect(vm.uiState.cart.count == 1 && vm.uiState.navigateToReceipt == nil)
        #expect(try await f.dao.all().isEmpty)
    }

    @Test func `given a gateway error when paying then the draft is discarded and the error is shown`() async throws {
        payments.authorizeResult.set(.error(message: "Network error, try again"))
        let vm = viewModel()
        fill(vm, Catalog.popcorn.barcode)
        await vm.onPayClick()?.value
        #expect(vm.uiState.paymentError == "Network error, try again")
        #expect(try await f.dao.all().isEmpty)
    }

    @Test func `offline card terminal auth is saved as stored offline`() async throws {
        payments.authorizeResult.set(.approved(reference: nil, cardLast4: "4242", storedOffline: true, offlineToken: "4242424242424242"))
        let vm = viewModel()
        fill(vm, Catalog.popcorn.barcode)
        await vm.onPayClick()?.value
        let id = try #require(vm.uiState.navigateToReceipt)
        #expect(try await f.dao.record(id: id)?.paymentStatus == .storedOffline)
    }

    @Test func `online-only methods are blocked while offline but cash still goes through`() async throws {
        network.online.set(false)
        let vm = viewModel()
        let observing = Task { await vm.observe() }
        defer { observing.cancel() }
        await eventually { !vm.uiState.isOnline }
        fill(vm, Catalog.popcorn.barcode)
        vm.onPaymentMethodSelected(.stripeOnline)
        #expect(vm.onPayClick() == nil)
        #expect(vm.uiState.paymentError == "Stripe online needs a connection")
        #expect(payments.authorized.value.isEmpty)
        vm.onPaymentMethodSelected(.cash)
        #expect(vm.uiState.paymentError == nil) // picking another method clears the error
        await vm.onPayClick()?.value
        #expect(vm.uiState.navigateToReceipt != nil)
    }

    @Test func `paypal waits for buyer approval before charging`() async {
        let vm = viewModel()
        fill(vm, Catalog.popcorn.barcode)
        vm.onPaymentMethodSelected(.paypal)
        #expect(vm.onPayClick() == nil)
        #expect(vm.uiState.awaitingPayPalApproval && payments.authorized.value.isEmpty)
        await vm.onPayPalApproved().value
        #expect(!vm.uiState.awaitingPayPalApproval && payments.authorized.value.first?.method == .paypal)
    }

    @Test func `cancelling paypal charges nothing`() {
        let vm = viewModel()
        fill(vm, Catalog.popcorn.barcode)
        vm.onPaymentMethodSelected(.paypal)
        vm.onPayClick()
        vm.onPayPalCancelled()
        #expect(!vm.uiState.awaitingPayPalApproval && vm.uiState.paymentError == "Buyer cancelled PayPal")
        #expect(payments.authorized.value.isEmpty)
    }

    @Test func `failed local save keeps the cart and asks for a retry`() async {
        let vm = viewModel(repository: FailingRepository(inner: f.repository))
        fill(vm, Catalog.popcorn.barcode)
        await vm.onPayClick()?.value
        #expect(vm.uiState.paymentError == "Couldn't save sale, try again")
        #expect(vm.uiState.cart.count == 1 && !vm.uiState.isPaying)
    }

    @Test func `opening the tab kicks a resync of leftovers`() {
        _ = viewModel()
        #expect(f.scheduler.requests == 1)
    }

    @Test func `given an empty cart when pay is tapped then no draft or charge is made`() async throws {
        let vm = viewModel()
        #expect(vm.onPayClick() == nil)
        #expect(try await f.dao.all().isEmpty)
    }

    @Test func `given a charge in flight then the draft is already saved and a second tap does nothing`() async throws {
        payments.gate.set(false)
        let vm = viewModel()
        fill(vm, Catalog.popcorn.barcode)
        let task = vm.onPayClick()
        #expect(vm.onPayClick() == nil)
        await eventually { payments.authorized.value.count == 1 }
        #expect(try await f.dao.all().map(\.status) == [.awaitingPayment])
        payments.gate.set(true)
        await task?.value
        #expect(try await f.dao.all().count == 1)
    }

    @Test func `given connectivity changes then ui state follows the network monitor`() async {
        let vm = viewModel()
        let observing = Task { await vm.observe() }
        defer { observing.cancel() }
        network.online.set(false)
        await eventually { !vm.uiState.isOnline }
        network.online.set(true)
        await eventually { vm.uiState.isOnline }
    }

    @Test func `given conflicted and failed sales in the repo then the attention chip counts them`() async throws {
        let a = try await f.paidSale([CartLine(product: Catalog.popcorn, quantity: 1)])
        try await f.dao.markRejected(id: a.id, status: .conflict, reason: "X", conflictBarcode: nil)
        let b = try await f.paidSale([CartLine(product: Catalog.popcorn, quantity: 1)])
        try await f.dao.markRejected(id: b.id, status: .failed, reason: "X", conflictBarcode: nil)
        _ = try await f.paidSale([CartLine(product: Catalog.popcorn, quantity: 1)])
        let vm = viewModel()
        let observing = Task { await vm.observe() }
        defer { observing.cancel() }
        await eventually { vm.uiState.needsAttentionCount == 2 && vm.uiState.pendingSyncCount == 1 }
    }

    // MARK: PaymentSDK

    @Test func `payment sdk saves the draft first and asks the screen to open checkout`() async throws {
        let vm = viewModel()
        fill(vm, Catalog.popcorn.barcode)
        vm.onPaymentMethodSelected(.paymentSDK)
        await vm.onPayClick()?.value
        let request = try #require(vm.uiState.sdkCheckout)
        #expect(request.clientSecret == FakeMerchantBackend.clientSecret(request.saleId) && vm.uiState.isPaying)
        #expect(try await f.dao.record(id: request.saleId)?.status == .awaitingPayment)
        #expect(payments.authorized.value.isEmpty) // the POS processor never charges SDK sales
    }

    @Test func `payment sdk success completes the sale, logs credits and opens the receipt`() async throws {
        backend.status.set(.paid(transactionId: "txn_1", cardLast4: "4242"))
        let vm = viewModel()
        fill(vm, Catalog.popcorn.barcode)
        vm.onPaymentMethodSelected(.paymentSDK)
        await vm.onPayClick()?.value
        let saleId = try #require(vm.uiState.sdkCheckout?.saleId)
        vm.onSdkCheckoutFinished()
        await vm.onPaymentSdkResult(.success(.init(transactionId: "txn_1", amountInCents: 899, cardLast4: "4242", creditsEarned: 8, orderId: saleId)))?.value
        let record = try #require(try await f.dao.record(id: saleId))
        #expect(record.status == .pending && record.paymentReference == "txn_1" && record.cardLast4 == "4242")
        let credits = try #require(try await f.dao.events(id: saleId).last)
        #expect(credits.type == "CREDITS_EARNED" && credits.detail == "Customer earned 8 credits")
        #expect(vm.uiState.navigateToReceipt == saleId && vm.uiState.cart.isEmpty && vm.uiState.sdkCheckout == nil)
    }

    @Test func `cancelling payment sdk discards the draft and keeps the cart`() async throws {
        let vm = viewModel()
        fill(vm, Catalog.popcorn.barcode)
        vm.onPaymentMethodSelected(.paymentSDK)
        await vm.onPayClick()?.value
        let saleId = try #require(vm.uiState.sdkCheckout?.saleId)
        await vm.onPaymentSdkResult(.cancelled)?.value
        #expect(try await f.dao.record(id: saleId) == nil)
        #expect(vm.uiState.paymentError == "Customer cancelled PaymentSDK checkout")
        #expect(vm.uiState.cart.count == 1 && !vm.uiState.isPaying)
    }

    @Test func `payment sdk success after process death still completes the right sale`() async throws {
        backend.status.set(.paid(transactionId: "txn_9", cardLast4: "4242"))
        let draft = try await f.repository.createDraft(lines: [CartLine(product: Catalog.popcorn, quantity: 1)], method: .paymentSDK)
        let fresh = viewModel() // a new view model: no pending sale id in memory
        await fresh.onPaymentSdkResult(.success(.init(transactionId: "txn_9", amountInCents: 899, cardLast4: "4242", orderId: draft.id)))?.value
        #expect(try await f.dao.record(id: draft.id)?.status == .pending)
        #expect(fresh.uiState.navigateToReceipt == draft.id)
    }

    @Test func `payment sdk with no credits logs no credits event`() async throws {
        backend.status.set(.paid(transactionId: "t", cardLast4: "4242"))
        let draft = try await f.repository.createDraft(lines: [CartLine(product: Catalog.popcorn, quantity: 1)], method: .paymentSDK)
        await viewModel().onPaymentSdkResult(.success(.init(transactionId: "t", amountInCents: 899, cardLast4: "4242", creditsEarned: 0, orderId: draft.id)))?.value
        #expect(try await !f.dao.events(id: draft.id).contains { $0.type == "CREDITS_EARNED" })
    }

    @Test func `payment sdk result with no sale to complete is ignored`() {
        #expect(viewModel().onPaymentSdkResult(.cancelled) == nil)
    }

    @Test func `payment sdk uses the server's price and stops if it differs from the cart`() async throws {
        backend.serverAmountCents.set(1)
        let vm = viewModel()
        fill(vm, Catalog.popcorn.barcode)
        vm.onPaymentMethodSelected(.paymentSDK)
        await vm.onPayClick()?.value
        #expect(try await f.dao.all().isEmpty && vm.uiState.sdkCheckout == nil)
        #expect(vm.uiState.paymentError == "Prices changed, please rescan" && !vm.uiState.isPaying)
    }

    @Test func `payment sdk discards the draft when the backend can't start a payment`() async throws {
        backend.failCreate.set(true)
        let vm = viewModel()
        fill(vm, Catalog.popcorn.barcode)
        vm.onPaymentMethodSelected(.paymentSDK)
        await vm.onPayClick()?.value
        #expect(try await f.dao.all().isEmpty && vm.uiState.sdkCheckout == nil)
        #expect(vm.uiState.paymentError == "Couldn't reach the server, try again" && !vm.uiState.isPaying)
    }

    @Test func `payment sdk success the server didn't record keeps the draft and opens no receipt`() async throws {
        let vm = viewModel()
        fill(vm, Catalog.popcorn.barcode)
        vm.onPaymentMethodSelected(.paymentSDK)
        await vm.onPayClick()?.value
        let saleId = try #require(vm.uiState.sdkCheckout?.saleId)
        await vm.onPaymentSdkResult(.success(.init(transactionId: "txn_1", amountInCents: 899, cardLast4: "4242", orderId: saleId)))?.value
        #expect(try await f.dao.record(id: saleId)?.status == .awaitingPayment)
        #expect(vm.uiState.navigateToReceipt == nil)
        #expect(vm.uiState.paymentError == "Payment not confirmed by the server. Check Activity.")
    }

    @Test func `payment sdk cancel after the server took the money still completes the sale`() async throws {
        backend.status.set(.paid(transactionId: "txn_server", cardLast4: "4242"))
        let vm = viewModel()
        fill(vm, Catalog.popcorn.barcode)
        vm.onPaymentMethodSelected(.paymentSDK)
        await vm.onPayClick()?.value
        let saleId = try #require(vm.uiState.sdkCheckout?.saleId)
        await vm.onPaymentSdkResult(.cancelled)?.value
        let record = try #require(try await f.dao.record(id: saleId))
        #expect(record.status == .pending && record.paymentReference == "txn_server")
        #expect(vm.uiState.navigateToReceipt == saleId)
    }
}
