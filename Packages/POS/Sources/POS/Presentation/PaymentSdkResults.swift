import PaymentSDK

// The POS has its own `PaymentResult`/`PaymentRequest`, and so does the SDK. **`PaymentSDK::PaymentResult`**
// (a "module selector") picks the SDK's one ≈ Kotlin's `import com.paymentsdk.api.PaymentResult as SdkPaymentResult`.
typealias SdkPaymentResult = PaymentSDK::PaymentResult
typealias SdkPaymentRequest = PaymentSDK::PaymentRequest

extension SdkPaymentResult {
    /// Declines and network errors are retried inside the SDK, so only its final outcome reaches the POS.
    /// ≈ Android's `fun SdkPaymentResult.toPosPaymentResult()`.
    func toPosPaymentResult() -> PaymentResult {
        switch self {
        case .success(let success): .approved(reference: success.transactionId, cardLast4: success.cardLast4)
        // New in PaymentSDK 1.6.0: we don't know yet whether the customer was charged. Without this line the
        // build fails with "switch must be exhaustive": the SDK's new enum case is a source-breaking change.
        // TODO(you): the POS has no "pending" state yet, so this shows an error that says NOT to charge again.
        //  Better: add `case pending(orderId:)` to the POS `PaymentResult`, show "Payment processing", and ask the
        //  backend for the order's status (it knows the truth from the signed webhook).
        case .processing(let processing):
            .error(message: "Payment still processing for order \(processing.orderId). Check its status before charging again.")
        case .cancelled: .error(message: "Customer cancelled PaymentSDK checkout")
        case .failed(let failed): .error(message: "PaymentSDK: \(failed.message)")
        }
    }
}
