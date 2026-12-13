import Network

/// Real connectivity from **`NWPathMonitor`** ≈ Android's `AndroidNetworkMonitor` (a `ConnectivityManager.NetworkCallback`
/// wrapped in a `callbackFlow`).
///
/// Extra on iOS: `simulateOffline`. The iOS Simulator has no airplane mode (it shares the Mac's network), so Sync Lab
/// gets a switch to fake being offline. On a real phone, airplane mode works too.
final class SystemNetworkMonitor: NetworkMonitor {

    private struct State: Sendable { var pathOnline = true; var simulateOffline = false }

    private let state = StateStream(State())
    private let monitor = NWPathMonitor()

    init() {
        // `pathUpdateHandler` is called on every change ≈ `onAvailable` / `onLost` callbacks.
        monitor.pathUpdateHandler = { [state] path in
            state.update { $0.pathOnline = path.status == .satisfied } // `.satisfied` ≈ NET_CAPABILITY_VALIDATED
        }
        monitor.start(queue: .global(qos: .utility))
    }

    deinit { monitor.cancel() } // ≈ `unregisterNetworkCallback` in `awaitClose`

    var isOnline: AsyncStream<Bool> {
        state.stream { $0.pathOnline && !$0.simulateOffline }
    }

    var simulatingOffline: Bool { state.value.simulateOffline }

    func setSimulateOffline(_ offline: Bool) {
        state.update { $0.simulateOffline = offline }
    }
}

// `NWPathMonitor` is thread-safe but isn't marked `Sendable` yet; this promise tells Swift 6 it's OK.
extension SystemNetworkMonitor: @unchecked Sendable {}
