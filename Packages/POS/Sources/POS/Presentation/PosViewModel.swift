import Observation

/// Cart, scanning and payment for the POS tab. Scanner + checkout share this one view model.
/// ≈ Android's `@HiltViewModel class PosViewModel`.
///
/// - **`@MainActor`**: all its code runs on the main thread ≈ `viewModelScope` on `Dispatchers.Main`.
/// - **`@Observable`**: SwiftUI redraws when `uiState` changes ≈ collecting a `StateFlow` with `collectAsStateWithLifecycle()`.
/// - Actions return the **`Task`** they start (≈ the `Job` from `launch`), so tests can `await task.value`.
///   `@discardableResult` lets the screens ignore it.
@MainActor
@Observable
final class PosViewModel {

    /// `private(set)`: only this class writes it ≈ `private val _state` + public `val state: StateFlow`.
    private(set) var uiState = PosUiState()

    /// **`@ObservationIgnored`**: changing it doesn't redraw anything ≈ a plain private field next to the StateFlow.
    @ObservationIgnored private var pendingSdkSaleId: String?

    @ObservationIgnored private let scanner: any BarcodeScanner
    @ObservationIgnored private let catalog: ProductCatalog
    @ObservationIgnored private let repository: any PosRepository
    @ObservationIgnored private let payments: any PaymentProcessor
    @ObservationIgnored private let merchantBackend: any MerchantBackend
    @ObservationIgnored private let networkMonitor: any NetworkMonitor

    init(scanner: any BarcodeScanner, catalog: ProductCatalog, repository: any PosRepository, payments: any PaymentProcessor,
         merchantBackend: any MerchantBackend, networkMonitor: any NetworkMonitor) {
        self.scanner = scanner
        self.catalog = catalog
        self.repository = repository
        self.payments = payments
        self.merchantBackend = merchantBackend
        self.networkMonitor = networkMonitor
        // Opening the tab kicks a resync of anything a killed app left PENDING ≈ Android's `init { repository.syncPending() }`.
        repository.syncPending()
    }

    /// Follows connectivity and the counts while the screen is visible ≈ the `combine(...).stateIn(WhileSubscribed)`.
    /// Called from the view's **`.task { }`** (≈ `LaunchedEffect(Unit)`), which cancels it when the view goes away.
    /// **`withTaskGroup`** runs the three loops side by side ≈ three `launch { flow.collect { } }` in one scope.
    func observe() async {
        let online = networkMonitor.isOnline
        let pending = repository.observePendingCount()
        let attention = repository.observeNeedsAttentionCount()
        await withTaskGroup(of: Void.self) { group in
            group.addTask { for await value in online { await self.setOnline(value) } }
            group.addTask { for await value in pending { await self.setPendingCount(value) } }
            group.addTask { for await value in attention { await self.setAttentionCount(value) } }
        }
    }

    private func setOnline(_ value: Bool) { uiState.isOnline = value }
    private func setPendingCount(_ value: Int) { uiState.pendingSyncCount = value }
    private func setAttentionCount(_ value: Int) { uiState.needsAttentionCount = value }

    // MARK: - Scanning

    @discardableResult
    func onScanClick() -> Task<Void, Never>? {
        if uiState.isScanning { return nil }
        uiState.isScanning = true
        uiState.scanMessage = nil
        return Task {
            let barcode = await scanner.scan()
            uiState.isScanning = false
            addToCart(barcode)
        }
    }

    /// Keyed entry -- what a cashier does when a label won't scan.
    func onManualEntry(_ barcode: String) {
        let trimmed = barcode.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { addToCart(trimmed) }
    }

    func onIncrement(_ barcode: String) { changeQuantity(barcode, delta: 1) }
    func onDecrement(_ barcode: String) { changeQuantity(barcode, delta: -1) }

    // MARK: - Checkout

    func onPaymentMethodSelected(_ method: PaymentMethod) {
        uiState.paymentMethod = method
        uiState.paymentError = nil
    }

    func onTestCardSelected(_ card: TestCard) {
        uiState.testCard = card
        uiState.paymentError = nil
    }

    @discardableResult
    func onPayClick() -> Task<Void, Never>? {
        let state = uiState
        if state.cart.isEmpty || state.isPaying { return nil }
        if !state.isAvailable(state.paymentMethod) {
            uiState.paymentError = "\(state.paymentMethod.label) needs a connection"
            return nil
        }
        switch state.paymentMethod {
        case .paypal:
            uiState.awaitingPayPalApproval = true
            uiState.paymentError = nil
            return nil
        case .paymentSDK:
            return startSdkCheckout(state)
        default:
            return pay(state)
        }
    }

    @discardableResult
    func onPayPalApproved() -> Task<Void, Never> {
        uiState.awaitingPayPalApproval = false
        return pay(uiState)
    }

    func onPayPalCancelled() {
        uiState.awaitingPayPalApproval = false
        uiState.paymentError = "Buyer cancelled PayPal"
    }

    func onReceiptNavigated() { uiState.navigateToReceipt = nil }

    // MARK: - PaymentSDK

    /// The SDK sheet has closed ≈ Android's `onSdkCheckoutLaunched()` (Android clears it on launch; on iOS the
    /// sheet stays open while the request is set, so it's cleared when the sheet closes).
    func onSdkCheckoutFinished() { uiState.sdkCheckout = nil }

    /// ≈ `onPaymentSdkResult(result)`.
    @discardableResult
    func onPaymentSdkResult(_ result: SdkPaymentResult) -> Task<Void, Never>? {
        // Success carries the order id, so this still works if the app was killed while checkout was open.
        var saleId = pendingSdkSaleId
        if case .success(let success) = result, !success.orderId.isEmpty { saleId = success.orderId }
        guard let saleId else { return nil }
        pendingSdkSaleId = nil

        return Task {
            do {
                // The server decides, not the SDK result: catches a faked success and a lost one.
                switch try await merchantBackend.paymentStatus(saleId: saleId) {
                case .paid(let transactionId, let cardLast4):
                    try await repository.completePayment(id: saleId, payment: .approved(reference: transactionId, cardLast4: cardLast4))
                    if case .success(let success) = result, success.creditsEarned > 0 {
                        try await repository.logEvent(id: saleId, type: "CREDITS_EARNED", detail: "Customer earned \(success.creditsEarned) credits")
                    }
                    finishSale(saleId)
                case .notPaid:
                    switch result.toPosPaymentResult() {
                    case .approved:
                        // SDK says paid, server says no: keep the row for reconciliation, don't trust either blindly.
                        uiState.isPaying = false
                        uiState.paymentError = "Payment not confirmed by the server. Check Activity."
                    case .declined(let reason):
                        try await fail(saleId, "Declined: \(reason)")
                    case .error(let message):
                        try await fail(saleId, message)
                    }
                }
            } catch {
                // Couldn't confirm or save: the AWAITING_PAYMENT row stays for reconciliation.
                uiState.isPaying = false
                uiState.paymentError = "Couldn't confirm the payment. Check Activity."
            }
        }
    }

    /// Same "row first, charge second" rule as `pay()`: the draft exists before the SDK takes any money.
    /// Then our backend prices the cart and creates the payment intent; the app only passes its client secret on.
    private func startSdkCheckout(_ state: PosUiState) -> Task<Void, Never> {
        uiState.isPaying = true
        uiState.paymentError = nil
        return Task {
            do {
                let draft = try await repository.createDraft(lines: state.cart, method: .paymentSDK)
                let session: PaymentSession
                do {
                    session = try await merchantBackend.createPaymentSession(saleId: draft.id, lines: state.cart)
                } catch {
                    try await fail(draft.id, "Couldn't reach the server, try again")
                    return
                }
                // The server's price wins; a mismatch means our local catalog is stale.
                if session.amountCents != draft.totalCents {
                    try await fail(draft.id, "Prices changed, please rescan")
                    return
                }
                pendingSdkSaleId = draft.id
                uiState.sdkCheckout = SdkCheckoutRequest(saleId: draft.id, clientSecret: session.clientSecret)
            } catch {
                uiState.isPaying = false
                uiState.paymentError = "Couldn't save sale, try again"
            }
        }
    }

    // MARK: - Private

    private func pay(_ state: PosUiState) -> Task<Void, Never> {
        uiState.isPaying = true
        uiState.paymentError = nil
        return Task {
            do {
                // Row first, charge second. If we die mid-charge there's an AWAITING_PAYMENT row with the
                // idempotency key to reconcile against -- never money with no record.
                let draft = try await repository.createDraft(lines: state.cart, method: state.paymentMethod)
                let request = PaymentRequest(
                    saleId: draft.id,
                    idempotencyKey: "\(draft.idempotencyKey):pay",
                    amountCents: draft.totalCents,
                    method: state.paymentMethod,
                    testCard: state.testCard
                )
                let result = await payments.authorize(request)
                switch result {
                case .approved:
                    try await repository.completePayment(id: draft.id, payment: result)
                    finishSale(draft.id)
                case .declined(let reason):
                    try await fail(draft.id, "Declined: \(reason)")
                case .error(let message):
                    try await fail(draft.id, message)
                }
            } catch {
                // Local write failed -- cart is kept so the cashier can just retry.
                uiState.isPaying = false
                uiState.paymentError = "Couldn't save sale, try again"
            }
        }
    }

    private func finishSale(_ saleId: String) {
        uiState.cart = []
        uiState.isPaying = false
        uiState.scanMessage = nil
        uiState.navigateToReceipt = saleId
    }

    private func fail(_ draftId: String, _ message: String) async throws {
        try await repository.discardDraft(id: draftId, reason: message)
        uiState.isPaying = false
        uiState.paymentError = message
    }

    private func addToCart(_ barcode: String) {
        guard let product = catalog.lookup(barcode) else {
            uiState.scanMessage = "Unknown item (\(barcode))"
            return
        }
        uiState.scanMessage = "Added \(product.name)"
        uiState.cart = Self.withQuantityDelta(uiState.cart, barcode: product.barcode, delta: 1)
            ?? uiState.cart + [CartLine(product: product, quantity: 1)]
    }

    private func changeQuantity(_ barcode: String, delta: Int) {
        if let cart = Self.withQuantityDelta(uiState.cart, barcode: barcode, delta: delta) { uiState.cart = cart }
    }

    /// `nil` if the barcode isn't in the cart. Lines that hit zero are dropped.
    private static func withQuantityDelta(_ cart: [CartLine], barcode: String, delta: Int) -> [CartLine]? {
        guard cart.contains(where: { $0.product.barcode == barcode }) else { return nil }
        // `compactMap` ≈ `mapNotNull`.
        return cart.compactMap { line in
            guard line.product.barcode == barcode else { return line }
            let quantity = line.quantity + delta
            return quantity > 0 ? CartLine(product: line.product, quantity: quantity) : nil
        }
    }
}
