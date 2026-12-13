// DATA › Sync: one sync run (upload pending sales, handle conflicts) ≈ Android's `PosSyncWorkerTest`
// (`TestListenableWorkerBuilder`). Real mock server + in-memory database.

import Foundation
import Testing
@testable import POS

/// ≈ `PosSyncWorkerTest`. Uses the real mock server over URLSession (zero latency) and in-memory SwiftData.
@Suite struct PosSyncWorkerTests {
    let hotDog = [CartLine(product: Catalog.hotDog, quantity: 1)]
    let popcorn = [CartLine(product: Catalog.popcorn, quantity: 1)]

    private func worker(_ f: RepoFixture, _ s: ServerFixture, payments: (any PaymentProcessor)? = nil) -> PosSyncWorker {
        PosSyncWorker(dao: f.dao, api: s.api, payments: payments ?? SimulatedPaymentProcessor(api: s.api, networkMonitor: FakeNetworkMonitor()))
    }

    @Test func `given nothing pending then the worker succeeds without calling the api`() async throws {
        let f = try RepoFixture()
        let s = ServerFixture(failureRate: 100, randomPercent: { 0 }) // would 503 if called
        #expect(await worker(f, s).doWork(runAttemptCount: 0) == .success)
    }

    @Test func `given a pending sale when the backend accepts then it is synced with the server reference`() async throws {
        let f = try RepoFixture()
        let s = ServerFixture()
        let draft = try await f.paidSale(popcorn)
        #expect(await worker(f, s).doWork(runAttemptCount: 0) == .success)
        let record = try #require(try await f.dao.record(id: draft.id))
        #expect(record.status == .synced)
        #expect(record.serverReference == "TXN-" + draft.idempotencyKey.suffix(8).uppercased()) // proves the stored key was sent
        #expect(try await f.dao.events(id: draft.id).suffix(2).map(\.type) == ["SYNC_ATTEMPT", "SYNCED"])
    }

    @Test func `given drafts and already synced rows then only pending sales are posted`() async throws {
        let f = try RepoFixture()
        let s = ServerFixture()
        let draft = try await f.repository.createDraft(lines: popcorn, method: .cash)
        #expect(await worker(f, s).doWork(runAttemptCount: 0) == .success)
        #expect(try await f.dao.record(id: draft.id)?.status == .awaitingPayment)
    }

    @Test func `given the last hot dog sold twice offline then the first syncs and the second is a conflict`() async throws {
        let time = StateStream<Int64>(1)
        let f = try RepoFixture(clock: { time.value })
        let s = ServerFixture()
        let first = try await f.paidSale(hotDog)
        time.set(2)
        let second = try await f.paidSale(hotDog)
        #expect(await worker(f, s).doWork(runAttemptCount: 0) == .success) // a conflict isn't retried
        #expect(try await f.dao.record(id: first.id)?.status == .synced)
        let conflict = try #require(try await f.dao.record(id: second.id))
        #expect(conflict.status == .conflict && conflict.statusReason == "INVENTORY_EXHAUSTED" && conflict.conflictBarcode == Catalog.hotDog.barcode)
        #expect(try await f.dao.events(id: second.id).last?.type == "CONFLICT")
    }

    @Test func `given a conflict then the next run leaves it alone`() async throws {
        let f = try RepoFixture()
        let s = ServerFixture(stock: [MockBackend.hotDogBarcode: 0])
        let sale = try await f.paidSale(hotDog)
        _ = await worker(f, s).doWork(runAttemptCount: 0)
        let events = try await f.dao.events(id: sale.id)
        _ = await worker(f, s).doWork(runAttemptCount: 0)
        #expect(try await f.dao.events(id: sale.id) == events)
    }

    @Test func `given a 503 then the sale stays pending and the worker retries`() async throws {
        let f = try RepoFixture()
        let s = ServerFixture(failureRate: 100, randomPercent: { 0 })
        let sale = try await f.paidSale(popcorn)
        #expect(await worker(f, s).doWork(runAttemptCount: 0) == .retry)
        #expect(try await f.dao.record(id: sale.id)?.status == .pending)
        #expect(try await f.dao.events(id: sale.id).last?.detail == "HTTP 503")
    }

    @Test func `given an io error then the sale stays pending and the worker retries`() async throws {
        let f = try RepoFixture()
        let unreachable = URLSessionPosAPI(baseURL: URL(string: "https://nobody-registered.test/")!, session: MockPosURLProtocol.makeSession())
        let sale = try await f.paidSale(popcorn)
        let w = PosSyncWorker(dao: f.dao, api: unreachable, payments: FakePaymentProcessor())
        #expect(await w.doWork(runAttemptCount: 0) == .retry)
        #expect(try await f.dao.record(id: sale.id)?.status == .pending)
    }

    @Test func `given retryable errors on the fifth attempt then the worker gives up but keeps the row pending`() async throws {
        let f = try RepoFixture()
        let s = ServerFixture(failureRate: 100, randomPercent: { 0 })
        let sale = try await f.paidSale(popcorn)
        #expect(await worker(f, s).doWork(runAttemptCount: 4) == .retry)
        #expect(await worker(f, s).doWork(runAttemptCount: 5) == .failure)
        #expect(try await f.dao.record(id: sale.id)?.status == .pending)
    }

    @Test func `given the attempt count then it is logged one based`() async throws {
        let f = try RepoFixture()
        let sale = try await f.paidSale(popcorn)
        _ = await worker(f, ServerFixture()).doWork(runAttemptCount: 2)
        #expect(try await f.dao.events(id: sale.id).contains { $0.type == "SYNC_ATTEMPT" && $0.detail == "run 3" })
    }

    @Test func `given the response is lost after the backend took the sale then the retry is a duplicate not a conflict`() async throws {
        let f = try RepoFixture()
        let s = ServerFixture()
        let sale = try await f.paidSale(hotDog)
        let request = try #require(try await f.dao.record(id: sale.id)).toRequest(paymentReference: nil)
        _ = try await s.api.postTransaction(idempotencyKey: sale.idempotencyKey, body: request) // "response lost"
        #expect(await worker(f, s).doWork(runAttemptCount: 1) == .success)
        #expect(try await f.dao.record(id: sale.id)?.status == .synced)
        #expect(try await f.dao.events(id: sale.id).last?.detail?.contains("DUPLICATE") == true)
    }

    @Test func `given a manager override then the flag is sent and the backend lets stock go negative`() async throws {
        let f = try RepoFixture()
        let s = ServerFixture(stock: [MockBackend.hotDogBarcode: 0])
        let sale = try await f.paidSale(hotDog)
        _ = await worker(f, s).doWork(runAttemptCount: 0)
        try await f.repository.requeueWithManagerOverride(id: sale.id)
        _ = await worker(f, s).doWork(runAttemptCount: 0)
        #expect(try await f.dao.record(id: sale.id)?.status == .synced)
        #expect(s.backend.stockOf(MockBackend.hotDogBarcode) == -1)
    }

    @Test func `given an offline card auth when forwarded ok then payment is approved and the sale posts with the new reference`() async throws {
        let f = try RepoFixture()
        let s = ServerFixture()
        let sale = try await f.paidSale(popcorn, method: .cardTerminal,
                                        payment: .approved(reference: nil, cardLast4: "4242", storedOffline: true, offlineToken: "4242424242424242"))
        _ = await worker(f, s).doWork(runAttemptCount: 0)
        let record = try #require(try await f.dao.record(id: sale.id))
        #expect(record.paymentStatus == .approved && record.paymentReference?.hasPrefix("pi_") == true && record.offlinePaymentToken == nil)
        #expect(record.status == .synced)
        #expect(try await f.dao.events(id: sale.id).map(\.type).contains("OFFLINE_PAYMENT_FORWARDED"))
    }

    @Test func `given an offline card that declines when forwarded then the sale fails and is never posted`() async throws {
        let f = try RepoFixture()
        let s = ServerFixture()
        let sale = try await f.paidSale(popcorn, method: .cardTerminal,
                                        payment: .approved(reference: nil, cardLast4: "0002", storedOffline: true, offlineToken: "4000000000000002"))
        #expect(await worker(f, s).doWork(runAttemptCount: 0) == .success)
        let record = try #require(try await f.dao.record(id: sale.id))
        #expect(record.status == .failed && record.paymentStatus == .declined)
        #expect(record.statusReason == "OFFLINE_PAYMENT_DECLINED: generic_decline")
        #expect(s.backend.stockOf(Catalog.popcorn.barcode) == 99) // never posted
    }

    @Test func `given the forward errors then the sale stays stored offline and the worker retries`() async throws {
        let f = try RepoFixture()
        let payments = FakePaymentProcessor()
        payments.authorizeResult.set(.error(message: "Network error, try again"))
        let sale = try await f.paidSale(popcorn, method: .cardTerminal,
                                        payment: .approved(reference: nil, cardLast4: "4242", storedOffline: true, offlineToken: "4242424242424242"))
        #expect(await worker(f, ServerFixture(), payments: payments).doWork(runAttemptCount: 0) == .retry)
        #expect(try await f.dao.record(id: sale.id)?.paymentStatus == .storedOffline)
    }

    @Test func `given another 4xx with no readable body then the reason falls back to the http code`() async throws {
        struct Rejecting: PosAPI {
            func postTransaction(idempotencyKey: String, body: TransactionRequest) async throws -> TransactionResponse { throw PosAPIError(code: 422, body: Data()) }
            func createPayment(idempotencyKey: String, body: PaymentDTO) async throws -> PaymentResponse { fatalError() }
            func createRefund(idempotencyKey: String, body: RefundDTO) async throws -> RefundResponse { fatalError() }
        }
        let f = try RepoFixture()
        let sale = try await f.paidSale(popcorn)
        _ = await PosSyncWorker(dao: f.dao, api: Rejecting(), payments: FakePaymentProcessor()).doWork(runAttemptCount: 0)
        let record = try #require(try await f.dao.record(id: sale.id))
        #expect(record.status == .failed && record.statusReason == "HTTP_422")
    }
}
