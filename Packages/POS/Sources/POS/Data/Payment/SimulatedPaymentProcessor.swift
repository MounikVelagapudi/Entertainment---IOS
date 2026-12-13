import Foundation

/// Mimics each provider's shape against the mock `v1/payments` endpoint. ≈ Android's `SimulatedPaymentProcessor`.
///
/// - CARD_TERMINAL -> Stripe Terminal. Online: PaymentIntent created + confirmed. Offline: approved locally and
///   stored for forwarding (Stripe Terminal "offline mode").
/// - STRIPE_ONLINE -> Stripe PaymentSheet. Online only.
/// - PAYPAL        -> PayPal order create + capture, after the buyer approves. Online only.
/// - CASH          -> no gateway at all.
/// - PAYMENT_SDK   -> charged inside the SDK's checkout screen, never here.
struct SimulatedPaymentProcessor: PaymentProcessor {
    let api: any PosAPI
    let networkMonitor: any NetworkMonitor

    func authorize(_ request: PaymentRequest) async -> PaymentResult {
        let online = await networkMonitor.currentlyOnline()
        if request.method.requiresNetwork && !online {
            return .error(message: "\(request.method.label) needs a connection")
        }
        switch request.method {
        case .cash:
            return .approved(reference: "CASH-" + request.saleId.prefix(8), cardLast4: nil)
        case .cardTerminal:
            if online {
                return await charge(request.idempotencyKey, PaymentDTO(provider: "stripe_terminal", amountCents: request.amountCents, testCardNumber: request.testCard.number))
            }
            // The risk the merchant takes on: we won't know about a decline until this is forwarded.
            // Real terminals cap offline amounts for that reason.
            return .approved(reference: nil, cardLast4: request.testCard.last4, storedOffline: true, offlineToken: request.testCard.number)
        case .stripeOnline:
            return await charge(request.idempotencyKey, PaymentDTO(provider: "stripe", amountCents: request.amountCents, testCardNumber: request.testCard.number))
        case .paypal:
            return await charge(request.idempotencyKey, PaymentDTO(provider: "paypal", amountCents: request.amountCents))
        case .paymentSDK:
            // Charged inside the SDK's checkout UI; PosViewModel completes the sale from its result.
            return .error(message: "PaymentSDK payments are taken in its checkout screen")
        }
    }

    func forwardOffline(saleId: String, idempotencyKey: String, amountCents: Int64, token: String) async -> PaymentResult {
        await charge(idempotencyKey, PaymentDTO(provider: "stripe_terminal", amountCents: amountCents, testCardNumber: token))
    }

    func refund(method: PaymentMethod, paymentReference: String?, amountCents: Int64, idempotencyKey: String) async -> RefundResult {
        if method == .paymentSDK { return .error(message: "PaymentSDK doesn't support refunds yet") }
        guard method != .cash, let paymentReference else {
            return .refunded(reference: "CASH-REFUND-" + UUID().uuidString.lowercased().prefix(8))
        }
        do {
            return .refunded(reference: try await api.createRefund(idempotencyKey: idempotencyKey, body: RefundDTO(paymentReference: paymentReference, amountCents: amountCents)).id)
        } catch let error as PosAPIError {
            return .error(message: "Refund failed (\(error.code))")
        } catch {
            return .error(message: "Network error, try again")
        }
    }

    private func charge(_ idempotencyKey: String, _ body: PaymentDTO) async -> PaymentResult {
        do {
            let response = try await api.createPayment(idempotencyKey: idempotencyKey, body: body)
            return .approved(reference: response.id, cardLast4: response.last4)
        } catch let error as PosAPIError {
            if error.code == 402 {
                return .declined(reason: error.errorResponse?.declineCode ?? "card_declined")
            }
            return .error(message: "Payment failed (\(error.code))")
        } catch {
            return .error(message: "Network error, try again")
        }
    }
}
