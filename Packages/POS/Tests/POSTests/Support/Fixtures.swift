// SUPPORT › Fixtures: ready-wired real objects for tests ≈ a `@Before fun setUp()` building them.
// `RepoFixture` = real repository over an in-memory SwiftData database (≈ `Room.inMemoryDatabaseBuilder`).
// `ServerFixture` = the real mock server behind a real `URLSession`, on its own host so tests run in parallel
// (≈ one `MockWebServer` per test).

import Foundation
import Testing
@testable import POS

/// A fresh in-memory database + repository per test ≈ `Room.inMemoryDatabaseBuilder(...)` in `@Before`.
struct RepoFixture {
    let dao: TransactionDao
    let scheduler = RecordingScheduler()
    let repository: OfflineFirstPosRepository

    init(clock: @escaping @Sendable () -> Int64 = { currentTimeMillis() }) throws {
        dao = TransactionDao(modelContainer: try PosDatabase.make(inMemory: true))
        repository = OfflineFirstPosRepository(dao: dao, syncScheduler: scheduler, now: clock)
    }

    /// A paid PENDING sale, the way checkout leaves it.
    func paidSale(_ lines: [CartLine], method: PaymentMethod = .cash, payment: PaymentResult = .approved(reference: "CASH-1", cardLast4: nil)) async throws -> SaleDraft {
        let draft = try await repository.createDraft(lines: lines, method: method)
        try await repository.completePayment(id: draft.id, payment: payment)
        return draft
    }
}

/// A MockPosServer reachable through a real URLSession, under its own host so tests can run in parallel.
struct ServerFixture {
    let backend: MockBackend
    let server: MockPosServer
    let api: URLSessionPosAPI

    init(failureRate: Int = 0, stock: [String: Int] = [MockBackend.hotDogBarcode: 1], latencyMs: Int64 = 0,
         randomPercent: @escaping @Sendable () -> Int = { 99 }) {
        backend = MockBackend(latencyMs: latencyMs, failureRatePercent: failureRate, initialStock: stock)
        server = MockPosServer(backend: backend, randomPercent: randomPercent)
        let host = "pos-\(UUID().uuidString.lowercased()).test"
        MockPosURLProtocol.register(server, host: host)
        api = URLSessionPosAPI(baseURL: URL(string: "https://\(host)/")!, session: MockPosURLProtocol.makeSession())
    }
}

enum Catalog {
    static let catalog = ProductCatalog()
    static let popcorn = catalog.lookup("012345678905")!
    static let soda = catalog.lookup("042100005264")!
    static let hotDog = catalog.lookup("490000000016")!
}
