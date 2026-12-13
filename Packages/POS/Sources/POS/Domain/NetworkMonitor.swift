/// Is the device online? ≈ Android's `interface NetworkMonitor { val isOnline: Flow<Boolean> }`.
protocol NetworkMonitor: Sendable {
    /// A new stream for each reader: the current state first, then every change ≈ a `Flow<Boolean>`.
    var isOnline: AsyncStream<Bool> { get }
}

extension NetworkMonitor {
    /// The state right now ≈ `isOnline.first()`.
    func currentlyOnline() async -> Bool {
        await isOnline.firstValue() ?? false
    }
}
