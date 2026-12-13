/// Server-side state for `MockPosServer`, exposed so the Sync Lab screen can tweak it at runtime.
/// In memory only -- resets when the app restarts. ≈ Android's `@Singleton class MockBackend`.
///
/// Each setting is a `StateStream` ≈ a `MutableStateFlow`, so Sync Lab redraws when it changes.
final class MockBackend: Sendable {
    static let hotDogBarcode = "490000000016"

    let latencyMs: StateStream<Int64>
    let failureRatePercent: StateStream<Int>
    /// Only barcodes that differ from `defaultStock` are listed.
    let stock: StateStream<[String: Int]>
    private let initialStock: [String: Int]
    private let defaultStock: Int

    /// Defaults match the README: 800 ms, 20% failures, 99 of everything except 1 hot dog.
    init(latencyMs: Int64 = 800, failureRatePercent: Int = 20, initialStock: [String: Int] = [hotDogBarcode: 1], defaultStock: Int = 99) {
        self.latencyMs = StateStream(latencyMs)
        self.failureRatePercent = StateStream(failureRatePercent)
        self.stock = StateStream(initialStock)
        self.initialStock = initialStock
        self.defaultStock = defaultStock
    }

    func setLatency(_ ms: Int64) { latencyMs.set(ms) }

    /// `min(max(...))` ≈ `coerceIn(0, 100)`.
    func setFailureRate(_ percent: Int) { failureRatePercent.set(min(max(percent, 0), 100)) }

    func stockOf(_ barcode: String) -> Int { stock.value[barcode] ?? defaultStock }

    /// Never below zero ≈ `coerceAtLeast(0)`. Atomic: `update` holds the lock ≈ `@Synchronized`.
    func adjustStock(_ barcode: String, delta: Int) {
        stock.update { stock in stock[barcode] = max((stock[barcode] ?? defaultStock) + delta, 0) }
    }

    func resetStock() { stock.set(initialStock) }

    /// Check-and-decrement in one step, so two terminals syncing at once can't both take the last unit.
    /// Returns the first barcode that's short, or `nil` if reserved. Override lets stock go negative --
    /// HQ reconciles the count later.
    func tryReserve(_ items: [TransactionItemDTO], override: Bool) -> String? {
        var short: String?
        stock.update { stock in
            let snapshot = stock // a copy, so the closures below don't capture the `inout` parameter
            let level = { (barcode: String) in snapshot[barcode] ?? self.defaultStock }
            if !override, let item = items.first(where: { level($0.barcode) < $0.quantity }) {
                short = item.barcode
                return
            }
            for item in items { stock[item.barcode] = (stock[item.barcode] ?? defaultStock) - item.quantity }
        }
        return short
    }
}
