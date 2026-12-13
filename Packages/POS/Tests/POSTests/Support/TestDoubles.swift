// SUPPORT › Test doubles: hand-written fakes for the POS module's dependencies.
// ≈ Android's fakes in `src/test` (or MockK). Swift has no MockK, so each fake is a small class that returns what
// the test chose and records calls ≈ `every { } returns` + `verify { }`.

import Foundation
import Testing
@testable import POS

/// Connectivity the test controls ≈ a `FakeNetworkMonitor(MutableStateFlow(true))`.
final class FakeNetworkMonitor: SystemNetworkMonitorControl, Sendable {
    let online: StateStream<Bool>
    init(online: Bool = true) { self.online = StateStream(online) }
    var isOnline: AsyncStream<Bool> { online.stream { $0 } }
    var simulatingOffline: Bool { !online.value }
    func setSimulateOffline(_ offline: Bool) { online.set(!offline) }
}

/// Counts sync requests instead of running them ≈ `mockk<PosSyncScheduler>(relaxed = true)` + `verify`.
final class RecordingScheduler: SyncScheduling, Sendable {
    private let count = StateStream(0)
    var requests: Int { count.value }
    func requestSync() { count.update { $0 += 1 } }
}

/// A payment processor with a scripted answer ≈ `coEvery { payments.authorize(any()) } returns ...`.
final class FakePaymentProcessor: PaymentProcessor, Sendable {
    let authorizeResult = StateStream<PaymentResult>(.approved(reference: "pi_test", cardLast4: "4242"))
    let refundResult = StateStream<RefundResult>(.refunded(reference: "re_test"))
    let authorized = StateStream<[PaymentRequest]>([])
    let refunds = StateStream<[(PaymentMethod, String?, Int64, String)]>([])
    /// When set, `authorize` waits until this is opened ≈ a `CompletableDeferred` gate.
    let gate = StateStream<Bool>(true)

    func authorize(_ request: PaymentRequest) async -> PaymentResult {
        authorized.update { $0.append(request) }
        for await open in gate.stream() where open { break }
        return authorizeResult.value
    }

    func forwardOffline(saleId: String, idempotencyKey: String, amountCents: Int64, token: String) async -> PaymentResult {
        authorizeResult.value
    }

    func refund(method: PaymentMethod, paymentReference: String?, amountCents: Int64, idempotencyKey: String) async -> RefundResult {
        refunds.update { $0.append((method, paymentReference, amountCents, idempotencyKey)) }
        return refundResult.value
    }
}

/// Returns a scripted barcode, no delay.
struct FakeScanner: BarcodeScanner {
    let barcode: String
    func scan() async -> String { barcode }
}

/// A repository whose writes can be made to fail ≈ `coEvery { repository.createDraft(...) } throws IOException()`.
struct FailingRepository: PosRepository {
    struct Boom: Error {}
    let inner: any PosRepository
    func createDraft(lines: [CartLine], method: PaymentMethod) async throws -> SaleDraft { throw Boom() }
    func completePayment(id: String, payment: PaymentResult) async throws { throw Boom() }
    func discardDraft(id: String, reason: String) async throws {}
    func observeTransaction(id: String) -> AsyncStream<Transaction?> { inner.observeTransaction(id: id) }
    func observeEvents(id: String) -> AsyncStream<[TransactionEvent]> { inner.observeEvents(id: id) }
    func observeAll() -> AsyncStream<[Transaction]> { inner.observeAll() }
    func observePendingCount() -> AsyncStream<Int> { inner.observePendingCount() }
    func observeNeedsAttentionCount() -> AsyncStream<Int> { inner.observeNeedsAttentionCount() }
    func idempotencyKeyOf(id: String) async throws -> String? { nil }
    func markRefundedAndVoided(id: String, refundReference: String) async throws {}
    func requeueWithManagerOverride(id: String) async throws {}
    func markShipToHome(id: String) async throws {}
    func logEvent(id: String, type: String, detail: String?) async throws {}
    func syncPending() {}
    func pruneSynced() async throws -> Int { 0 }
}

/// Our backend with scripted answers ≈ Android's `FakeMerchantBackend`.
final class FakeMerchantBackend: MerchantBackend, Sendable {
    struct Down: Error {}
    let status = StateStream<ServerPaymentStatus>(.notPaid)
    /// `nil` = charge what the cart says, like an up-to-date server.
    let serverAmountCents = StateStream<Int64?>(nil)
    let failCreate = StateStream(false)

    static func clientSecret(_ saleId: String) -> String { "pi_\(saleId)_secret_test" }

    func createPaymentSession(saleId: String, lines: [CartLine]) async throws -> PaymentSession {
        if failCreate.value { throw Down() }
        return PaymentSession(
            clientSecret: Self.clientSecret(saleId),
            amountCents: serverAmountCents.value ?? lines.reduce(0) { $0 + $1.lineTotalCents }
        )
    }

    func paymentStatus(saleId: String) async throws -> ServerPaymentStatus { status.value }
}
