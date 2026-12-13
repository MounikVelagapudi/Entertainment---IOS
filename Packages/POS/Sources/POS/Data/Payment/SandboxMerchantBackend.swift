import PaymentSDK

/// Stands in for our backend while there's no server. Everything here would run server-side:
/// the price lookup, the secret key, and the intent calls. ≈ Android's `@Singleton class SandboxMerchantBackend`.
///
/// An **`actor`** so `intentIdBySaleId` is safe from any thread ≈ the `ConcurrentHashMap` on Android.
actor SandboxMerchantBackend: MerchantBackend {

    /// On a real backend this lives in the server's environment / secret store. It must never ship in an app.
    private static let secretKey = PaymentSDKSandbox.secretKey

    struct UnknownItem: Error { let barcode: String }

    /// Plays the backend's own product database.
    private let priceList: ProductCatalog
    private var intentIdBySaleId: [String: String] = [:]

    init(priceList: ProductCatalog) {
        self.priceList = priceList
    }

    func createPaymentSession(saleId: String, lines: [CartLine]) async throws -> PaymentSession {
        var amountCents: Int64 = 0
        for line in lines {
            guard let product = priceList.lookup(line.product.barcode) else { throw UnknownItem(barcode: line.product.barcode) }
            amountCents += product.priceCents * Int64(line.quantity)
        }
        let intent = PaymentSDKSandbox.createPaymentIntent(secretKey: Self.secretKey, orderId: saleId, amountInCents: amountCents)
        intentIdBySaleId[saleId] = intent.id
        return PaymentSession(clientSecret: intent.clientSecret ?? "", amountCents: intent.amountInCents)
    }

    func paymentStatus(saleId: String) async throws -> ServerPaymentStatus {
        guard let intentId = intentIdBySaleId[saleId],
              let intent = PaymentSDKSandbox.retrievePaymentIntent(secretKey: Self.secretKey, paymentIntentId: intentId),
              intent.status == .succeeded,
              let transactionId = intent.transactionId
        else { return .notPaid }
        return .paid(transactionId: transactionId, cardLast4: intent.cardLast4)
    }
}
