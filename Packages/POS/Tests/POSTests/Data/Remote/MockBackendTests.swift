// DATA › Remote: the in-app fake backend (stock, idempotency keys, conflicts) ≈ Android's `MockBackendTest`.

import Foundation
import Testing
@testable import POS

/// ≈ `MockBackendTest` + `MockPosInterceptorTest`.
@Suite struct MockBackendTests {
    private func item(_ barcode: String, _ quantity: Int) -> TransactionItemDTO {
        TransactionItemDTO(barcode: barcode, name: "x", unitPriceCents: 1, quantity: quantity)
    }

    @Test func `given the default constructor then defaults match the README`() {
        let backend = MockBackend()
        #expect(backend.latencyMs.value == 800)
        #expect(backend.failureRatePercent.value == 20)
        #expect(backend.stockOf(MockBackend.hotDogBarcode) == 1)
        #expect(backend.stockOf("012345678905") == 99)
    }

    @Test func `given enough stock when reserving then it decrements and returns null`() {
        let backend = MockBackend()
        #expect(backend.tryReserve([item("012345678905", 2)], override: false) == nil)
        #expect(backend.stockOf("012345678905") == 97)
    }

    @Test func `given one short item in a multi item sale then nothing is decremented`() {
        let backend = MockBackend()
        #expect(backend.tryReserve([item("012345678905", 1), item(MockBackend.hotDogBarcode, 2)], override: false) == MockBackend.hotDogBarcode)
        #expect(backend.stockOf("012345678905") == 99)
        #expect(backend.stockOf(MockBackend.hotDogBarcode) == 1)
    }

    @Test func `given override then stock can go negative`() {
        let backend = MockBackend()
        #expect(backend.tryReserve([item(MockBackend.hotDogBarcode, 3)], override: true) == nil)
        #expect(backend.stockOf(MockBackend.hotDogBarcode) == -2)
    }

    @Test func `given manual adjustments then stock never drops below zero`() {
        let backend = MockBackend()
        backend.adjustStock(MockBackend.hotDogBarcode, delta: -5)
        #expect(backend.stockOf(MockBackend.hotDogBarcode) == 0)
    }

    @Test func `given changed stock when reset then the initial seed is back`() {
        let backend = MockBackend()
        backend.adjustStock("012345678905", delta: -10)
        backend.resetStock()
        #expect(backend.stockOf("012345678905") == 99)
    }

    @Test(arguments: [(-5, 0), (50, 50), (150, 100)])
    func `given failure rate input then it is clamped to 0-100`(input: Int, expected: Int) {
        let backend = MockBackend()
        backend.setFailureRate(input)
        #expect(backend.failureRatePercent.value == expected)
    }

    @Test func `given many terminals racing for the last hot dog then exactly one wins`() async {
        let backend = MockBackend()
        // **`withTaskGroup`** runs 50 tasks at once ≈ 50 coroutines on `Dispatchers.Default`.
        let wins = await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<50 { group.addTask { backend.tryReserve([TransactionItemDTO(barcode: MockBackend.hotDogBarcode, name: "x", unitPriceCents: 1, quantity: 1)], override: false) == nil } }
            return await group.reduce(0) { $0 + ($1 ? 1 : 0) }
        }
        #expect(wins == 1)
    }
}
