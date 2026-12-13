// DATA › Payment: the stand-in for our own backend ≈ Android's `SandboxMerchantBackendTest`.

import Testing
@testable import POS

/// ≈ `SandboxMerchantBackendTest`. Uses the SDK's real sandbox intents (no fakes).
@Suite struct SandboxMerchantBackendTests {
    let backend = SandboxMerchantBackend(priceList: ProductCatalog())

    @Test func `prices come from the backend's list, not from the app's cart`() async throws {
        let tampered = CartLine(product: Product(barcode: Catalog.popcorn.barcode, name: "Popcorn (L)", priceCents: 1), quantity: 2)
        let session = try await backend.createPaymentSession(saleId: "sale-1", lines: [tampered])
        #expect(session.amountCents == Catalog.popcorn.priceCents * 2)
    }

    @Test func `a new session is not paid yet`() async throws {
        _ = try await backend.createPaymentSession(saleId: "sale-1", lines: [CartLine(product: Catalog.popcorn, quantity: 1)])
        #expect(try await backend.paymentStatus(saleId: "sale-1") == .notPaid)
        #expect(try await backend.paymentStatus(saleId: "unknown-sale") == .notPaid)
    }

    @Test func `the session never prints its client secret`() async throws {
        let session = try await backend.createPaymentSession(saleId: "sale-1", lines: [CartLine(product: Catalog.popcorn, quantity: 1)])
        #expect(!String(describing: session).contains(session.clientSecret))
        #expect(!String(describing: SdkCheckoutRequest(saleId: "sale-1", clientSecret: session.clientSecret)).contains(session.clientSecret))
    }
}
