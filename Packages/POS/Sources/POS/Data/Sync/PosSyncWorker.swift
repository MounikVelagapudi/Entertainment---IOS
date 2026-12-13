import Foundation

/// Pushes every PENDING sale to the backend. Runs only once the device is online. ≈ Android's `PosSyncWorker`
/// (a WorkManager `CoroutineWorker`).
///
/// Per sale: forward the offline card auth first (if any), then post the transaction.
/// Retry only what time can fix (IO, 5xx). A 409 means the backend said no on business rules -- usually stock that
/// sold elsewhere while we were offline -- so the row goes to CONFLICT for an associate to resolve instead of
/// looping through backoff forever.
struct PosSyncWorker: Sendable {

    /// ≈ WorkManager's `Result.success()` / `Result.retry()` / `Result.failure()`.
    enum Result: Sendable, Equatable { case success, retry, failure }

    static let uniqueWorkName = "pos_sync"
    static let maxAttempts = 5

    let dao: TransactionDao
    let api: any PosAPI
    let payments: any PaymentProcessor

    /// One pass ≈ `doWork()`. `runAttemptCount` starts at 0, like WorkManager's.
    func doWork(runAttemptCount: Int) async -> Result {
        var shouldRetry = false
        let pending = (try? await dao.getByStatus(.pending)) ?? []
        for sale in pending {
            let id = sale.id
            await log(id, "SYNC_ATTEMPT", "run \(runAttemptCount + 1)")

            let paymentReference: String?
            switch await forwardOfflinePayment(sale) {
            case .retry:
                shouldRetry = true
                continue
            case .declined:
                continue
            case .done(let reference):
                paymentReference = reference
            }

            // `do/catch` ≈ `try/catch`. Each `catch` pattern ≈ one `catch (e: Type)` branch.
            do {
                let response = try await api.postTransaction(idempotencyKey: sale.idempotencyKey, body: sale.toRequest(paymentReference: paymentReference))
                try? await dao.markSynced(id: id, serverReference: response.reference)
                await log(id, "SYNCED", "\(response.reference) (\(response.status))")
            } catch is CancellationError {
                return .retry // the app is stopping the work ≈ rethrowing CancellationException
            } catch let error as PosAPIError {
                if error.code >= 500 {
                    shouldRetry = true
                    await log(id, "SYNC_RETRYABLE", "HTTP \(error.code)")
                } else {
                    let body = error.errorResponse
                    let status: SyncStatus = error.code == 409 ? .conflict : .failed
                    let reason = body?.error ?? "HTTP_\(error.code)"
                    try? await dao.markRejected(id: id, status: status, reason: reason, conflictBarcode: body?.conflictingBarcode)
                    await log(id, status.rawValue, reason)
                }
            } catch {
                // Anything else is a transport problem (`URLError`) ≈ the `IOException` branch.
                shouldRetry = true
                await log(id, "SYNC_RETRYABLE", (error as? URLError).map { "\($0.code)" } ?? "IO error")
            }
        }

        if !shouldRetry { return .success }
        if runAttemptCount < Self.maxAttempts { return .retry }
        // Rows stay PENDING; the next checkout or app open schedules another pass.
        return .failure
    }

    /// ≈ the private `sealed interface Forward`.
    private enum Forward { case done(String?), retry, declined }

    private func forwardOfflinePayment(_ sale: TransactionRecord) async -> Forward {
        guard sale.paymentStatus == .storedOffline, let token = sale.offlinePaymentToken else {
            return .done(sale.paymentReference)
        }
        switch await payments.forwardOffline(saleId: sale.id, idempotencyKey: "\(sale.idempotencyKey):pay", amountCents: sale.totalCents, token: token) {
        case .approved(let reference, _, _, _):
            try? await dao.markOfflinePaymentForwarded(id: sale.id, reference: reference ?? "")
            await log(sale.id, "OFFLINE_PAYMENT_FORWARDED", reference)
            return .done(reference)
        case .declined(let reason):
            // Customer's gone with the goods and the card bounced -- merchant eats it.
            // Why real terminals cap offline amounts.
            try? await dao.setPaymentStatus(id: sale.id, paymentStatus: .declined)
            try? await dao.markRejected(id: sale.id, status: .failed, reason: "OFFLINE_PAYMENT_DECLINED: \(reason)", conflictBarcode: nil)
            await log(sale.id, "OFFLINE_PAYMENT_DECLINED", reason)
            return .declined
        case .error(let message):
            await log(sale.id, "SYNC_RETRYABLE", message)
            return .retry
        }
    }

    private func log(_ id: String, _ type: String, _ detail: String?) async {
        try? await dao.insertEvent(transactionId: id, type: type, detail: detail, atMillis: currentTimeMillis())
    }
}

extension TransactionRecord {
    /// ≈ `fun TransactionWithLines.toRequest(paymentReference)`.
    func toRequest(paymentReference: String?) -> TransactionRequest {
        TransactionRequest(
            clientTransactionId: id,
            createdAtMillis: createdAtMillis,
            currency: "USD",
            totalCents: totalCents,
            items: lines.map { TransactionItemDTO(barcode: $0.barcode, name: $0.name, unitPriceCents: $0.unitPriceCents, quantity: $0.quantity) },
            paymentMethod: paymentMethod.rawValue,
            paymentReference: paymentReference,
            managerOverride: managerOverride
        )
    }
}
