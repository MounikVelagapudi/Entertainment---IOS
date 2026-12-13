// PRESENTATION: turning a PaymentSDK result into POS state ≈ Android's `PaymentSdkResultsTest`.

import Foundation
import PaymentSDK
import Testing
@testable import POS

/// ≈ `PaymentSdkResultsTest`.
@Suite struct PaymentSdkResultsTests {
    @Test func `given sdk success then it maps to approved with the sdk transaction as reference`() {
        let result = SdkPaymentResult.success(.init(transactionId: "txn_1", amountInCents: 599, cardLast4: "4242", creditsEarned: 5, orderId: "o"))
        #expect(result.toPosPaymentResult() == .approved(reference: "txn_1", cardLast4: "4242"))
    }

    @Test func `given sdk processing then it maps to an error that warns not to charge again`() {
        let result = SdkPaymentResult.processing(.init(orderId: "order-1"))
        #expect(result.toPosPaymentResult() == .error(message: "Payment still processing for order order-1. Check its status before charging again."))
    }

    @Test func `given sdk cancelled then it maps to an error`() {
        #expect(SdkPaymentResult.cancelled.toPosPaymentResult() == .error(message: "Customer cancelled PaymentSDK checkout"))
    }

    @Test func `given sdk failure then the sdk message is kept`() {
        let result = SdkPaymentResult.failed(.init(reason: .notInitialized, message: "Call PaymentSDK.initialize first"))
        #expect(result.toPosPaymentResult() == .error(message: "PaymentSDK: Call PaymentSDK.initialize first"))
    }
}
