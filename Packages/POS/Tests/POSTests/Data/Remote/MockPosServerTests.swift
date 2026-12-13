// DATA › Remote: the mock HTTP server behind a real `URLSession` ≈ Android's `MockPosInterceptorTest`
// (an OkHttp Interceptor answering requests). Checks routes, status codes and JSON bodies.

import Foundation
import Testing
@testable import POS

@Suite struct MockPosServerTests {
    private func sale(_ id: String = "sale-1", barcode: String = MockBackend.hotDogBarcode, override: Bool = false) -> Data {
        try! JSONEncoder().encode(TransactionRequest(
            clientTransactionId: id, createdAtMillis: 0, currency: "USD", totalCents: 599,
            items: [TransactionItemDTO(barcode: barcode, name: "Hot Dog", unitPriceCents: 599, quantity: 1)], managerOverride: override))
    }

    private func payment(_ card: String?, provider: String = "stripe") -> Data {
        try! JSONEncoder().encode(PaymentDTO(provider: provider, amountCents: 599, testCardNumber: card))
    }

    private func server(failureRate: Int = 0, random: Int = 99) -> MockPosServer {
        MockPosServer(backend: MockBackend(latencyMs: 0, failureRatePercent: failureRate), randomPercent: { random })
    }

    @Test func `accepts a new transaction`() {
        let response = server().handle(method: "POST", path: "/v1/transactions", idempotencyKey: "key-12345678", body: sale())
        #expect(response.status == 201)
        #expect(response.json.contains("\"TXN-12345678\""))
        #expect(response.json.contains("ACCEPTED"))
    }

    @Test func `same idempotency key returns the original reference`() {
        let s = server()
        _ = s.handle(method: "POST", path: "/v1/transactions", idempotencyKey: "k1", body: sale())
        let replay = s.handle(method: "POST", path: "/v1/transactions", idempotencyKey: "k1", body: sale())
        #expect(replay.status == 200)
        #expect(replay.json.contains("DUPLICATE"))
    }

    @Test func `second sale of the last hot dog is a 409 conflict`() throws {
        let s = server()
        _ = s.handle(method: "POST", path: "/v1/transactions", idempotencyKey: "k1", body: sale("a"))
        let second = s.handle(method: "POST", path: "/v1/transactions", idempotencyKey: "k2", body: sale("b"))
        #expect(second.status == 409)
        let error = try JSONDecoder().decode(PosErrorResponse.self, from: second.body)
        #expect(error == PosErrorResponse(error: "INVENTORY_EXHAUSTED", conflictingBarcode: MockBackend.hotDogBarcode, clientTransactionId: "b"))
    }

    @Test func `manager override skips the stock check`() {
        let s = server()
        _ = s.handle(method: "POST", path: "/v1/transactions", idempotencyKey: "k1", body: sale("a"))
        #expect(s.handle(method: "POST", path: "/v1/transactions", idempotencyKey: "k2", body: sale("b", override: true)).status == 201)
    }

    @Test func `given a 409 then the key is not remembered and a retry after restock succeeds`() {
        let s = server()
        _ = s.handle(method: "POST", path: "/v1/transactions", idempotencyKey: "k1", body: sale("a"))
        #expect(s.handle(method: "POST", path: "/v1/transactions", idempotencyKey: "k2", body: sale("b")).status == 409)
        s.backend.adjustStock(MockBackend.hotDogBarcode, delta: 1)
        #expect(s.handle(method: "POST", path: "/v1/transactions", idempotencyKey: "k2", body: sale("b")).status == 201)
    }

    @Test func `given an accepted sale then a replay is a duplicate even when the backend is failing`() {
        let s = server(failureRate: 100, random: 0)
        s.backend.setFailureRate(0)
        _ = s.handle(method: "POST", path: "/v1/transactions", idempotencyKey: "k1", body: sale())
        s.backend.setFailureRate(100)
        #expect(s.handle(method: "POST", path: "/v1/transactions", idempotencyKey: "k1", body: sale()).status == 200)
    }

    @Test func `always-fail mode returns 503 on transactions only`() {
        let s = server(failureRate: 100, random: 0)
        #expect(s.handle(method: "POST", path: "/v1/transactions", idempotencyKey: "k1", body: sale()).status == 503)
        #expect(s.handle(method: "POST", path: "/v1/payments", idempotencyKey: "p1", body: payment("4242424242424242")).status == 200)
    }

    @Test func `given a 503 then the key is not burned and the retry is accepted`() {
        let s = server(failureRate: 100, random: 0)
        #expect(s.handle(method: "POST", path: "/v1/transactions", idempotencyKey: "k1", body: sale()).status == 503)
        s.backend.setFailureRate(0)
        #expect(s.handle(method: "POST", path: "/v1/transactions", idempotencyKey: "k1", body: sale()).status == 201)
    }

    @Test func `success card is approved and replays the same payment id`() {
        let s = server()
        let first = s.handle(method: "POST", path: "/v1/payments", idempotencyKey: "p1", body: payment("4242424242424242"))
        let again = s.handle(method: "POST", path: "/v1/payments", idempotencyKey: "p1", body: payment("4242424242424242"))
        #expect(first.status == 200 && first == again)
        #expect(first.json.contains("\"pi_"))
        #expect(first.json.contains("\"4242\""))
    }

    @Test(arguments: [("4000000000000002", "generic_decline"), ("4000000000009995", "insufficient_funds")])
    func `decline test cards return 402 with a decline code`(card: String, code: String) throws {
        let response = server().handle(method: "POST", path: "/v1/payments", idempotencyKey: "p1", body: payment(card))
        #expect(response.status == 402)
        #expect(try JSONDecoder().decode(PosErrorResponse.self, from: response.body).declineCode == code)
    }

    @Test func `given a declined key then the decline is replayed even with a good card`() {
        let s = server()
        _ = s.handle(method: "POST", path: "/v1/payments", idempotencyKey: "p1", body: payment("4000000000000002"))
        #expect(s.handle(method: "POST", path: "/v1/payments", idempotencyKey: "p1", body: payment("4242424242424242")).status == 402)
    }

    @Test func `paypal gets a PAYID reference`() {
        let response = server().handle(method: "POST", path: "/v1/payments", idempotencyKey: "p1", body: payment(nil, provider: "paypal"))
        #expect(response.json.contains("PAYID-"))
    }

    @Test func `refund succeeds and is idempotent`() {
        let s = server()
        let body = try! JSONEncoder().encode(RefundDTO(paymentReference: "pi_abcdef123456", amountCents: 599))
        let first = s.handle(method: "POST", path: "/v1/refunds", idempotencyKey: "r1", body: body)
        #expect(first.status == 200 && first.json.contains("re_ef123456"))
        #expect(s.handle(method: "POST", path: "/v1/refunds", idempotencyKey: "r1", body: body) == first)
    }

    @Test func `missing idempotency key is a 400`() {
        let response = server().handle(method: "POST", path: "/v1/transactions", idempotencyKey: nil, body: sale())
        #expect(response.status == 400 && response.json.contains("MISSING_IDEMPOTENCY_KEY"))
    }

    @Test func `unknown path is a 404 and so is a GET`() {
        #expect(server().handle(method: "POST", path: "/v1/nope", idempotencyKey: "k", body: Data()).status == 404)
        #expect(server().handle(method: "GET", path: "/v1/transactions", idempotencyKey: "k", body: Data()).status == 404)
    }

    @Test func `given unreadable bodies then all three are 400`() {
        let s = server()
        for path in ["/v1/transactions", "/v1/payments", "/v1/refunds"] {
            #expect(s.handle(method: "POST", path: path, idempotencyKey: "k-\(path)", body: Data("nope".utf8)).status == 400)
        }
    }

    @Test func `given latency is configured then the call waits at least that long`() async throws {
        let fixture = ServerFixture(latencyMs: 300)
        let clock = ContinuousClock() // ≈ measuring with System.nanoTime()
        let elapsed = try await clock.measure {
            _ = try await fixture.api.createPayment(idempotencyKey: "p1", body: PaymentDTO(provider: "stripe", amountCents: 1, testCardNumber: "4242424242424242"))
        }
        #expect(elapsed >= .milliseconds(300))
    }
}
