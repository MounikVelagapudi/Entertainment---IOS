// DATA › Payment: the simulated card / cash processor ≈ Android's `SimulatedPaymentProcessorTest`.

import Foundation
import PaymentSDK
import Testing
@testable import POS

/// ≈ `SimulatedPaymentProcessorTest`.
@Suite struct SimulatedPaymentProcessorTests {
    private func request(_ method: PaymentMethod, card: TestCard = .visaSuccess, key: String = "key:pay") -> POS::PaymentRequest {
        POS::PaymentRequest(saleId: "12345678-sale", idempotencyKey: key, amountCents: 599, method: method, testCard: card)
    }

    @Test func `given cash then it approves locally without touching the api, even offline`() async {
        let s = ServerFixture()
        let processor = SimulatedPaymentProcessor(api: s.api, networkMonitor: FakeNetworkMonitor(online: false))
        #expect(await processor.authorize(request(.cash)) == .approved(reference: "CASH-12345678", cardLast4: nil))
    }

    @Test func `given card terminal online then a stripe_terminal payment is created`() async {
        let processor = SimulatedPaymentProcessor(api: ServerFixture().api, networkMonitor: FakeNetworkMonitor())
        guard case .approved(let reference, let last4, let offline, _) = await processor.authorize(request(.cardTerminal)) else {
            Issue.record("not approved"); return
        }
        #expect(reference?.hasPrefix("pi_") == true && last4 == "4242" && !offline)
    }

    @Test func `given card terminal offline then it is stored offline with the card as token`() async {
        let processor = SimulatedPaymentProcessor(api: ServerFixture().api, networkMonitor: FakeNetworkMonitor(online: false))
        #expect(await processor.authorize(request(.cardTerminal, card: .genericDecline))
                == .approved(reference: nil, cardLast4: "0002", storedOffline: true, offlineToken: "4000000000000002"))
    }

    @Test(arguments: [PaymentMethod.stripeOnline, .paypal, .paymentSDK])
    func `given online-only methods while offline then they error without a call`(method: PaymentMethod) async {
        let processor = SimulatedPaymentProcessor(api: ServerFixture().api, networkMonitor: FakeNetworkMonitor(online: false))
        #expect(await processor.authorize(request(method)) == .error(message: "\(method.label) needs a connection"))
    }

    @Test(arguments: [(TestCard.genericDecline, "generic_decline"), (.insufficientFunds, "insufficient_funds")])
    func `given decline cards online then the decline code comes back`(card: TestCard, code: String) async {
        let processor = SimulatedPaymentProcessor(api: ServerFixture().api, networkMonitor: FakeNetworkMonitor())
        #expect(await processor.authorize(request(.stripeOnline, card: card)) == .declined(reason: code))
    }

    @Test func `given paypal then a PAYID reference comes back`() async {
        let processor = SimulatedPaymentProcessor(api: ServerFixture().api, networkMonitor: FakeNetworkMonitor())
        guard case .approved(let reference, let last4, _, _) = await processor.authorize(request(.paypal)) else { Issue.record("not approved"); return }
        #expect(reference?.hasPrefix("PAYID-") == true && last4 == nil)
    }

    @Test func `given a retried charge with the same key then the same payment id comes back`() async {
        let processor = SimulatedPaymentProcessor(api: ServerFixture().api, networkMonitor: FakeNetworkMonitor())
        let first = await processor.authorize(request(.stripeOnline))
        #expect(await processor.authorize(request(.stripeOnline)) == first)
    }

    @Test func `given a network failure then it is a retryable error`() async {
        let api = URLSessionPosAPI(baseURL: URL(string: "https://nobody-registered.test/")!, session: MockPosURLProtocol.makeSession())
        let processor = SimulatedPaymentProcessor(api: api, networkMonitor: FakeNetworkMonitor())
        #expect(await processor.authorize(request(.stripeOnline)) == .error(message: "Network error, try again"))
    }

    @Test func `given a payment sdk sale when refunding then it errors without touching the api`() async {
        let processor = SimulatedPaymentProcessor(api: ServerFixture().api, networkMonitor: FakeNetworkMonitor())
        #expect(await processor.refund(method: .paymentSDK, paymentReference: "txn", amountCents: 1, idempotencyKey: "k")
                == .error(message: "PaymentSDK doesn't support refunds yet"))
    }

    @Test func `given a cash sale or no reference when refunding then it refunds locally`() async {
        let processor = SimulatedPaymentProcessor(api: ServerFixture().api, networkMonitor: FakeNetworkMonitor())
        guard case .refunded(let reference) = await processor.refund(method: .cash, paymentReference: nil, amountCents: 1, idempotencyKey: "k") else {
            Issue.record("not refunded"); return
        }
        #expect(reference.hasPrefix("CASH-REFUND-"))
    }

    @Test func `given a card payment when refunding then the api refunds with the refund key`() async {
        let processor = SimulatedPaymentProcessor(api: ServerFixture().api, networkMonitor: FakeNetworkMonitor())
        #expect(await processor.refund(method: .cardTerminal, paymentReference: "pi_abcdef123456", amountCents: 599, idempotencyKey: "k:refund")
                == .refunded(reference: "re_ef123456"))
    }
}
