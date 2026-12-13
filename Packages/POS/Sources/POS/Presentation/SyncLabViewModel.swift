import Observation

/// ≈ `data class SyncLabUiState`.
struct SyncLabUiState: Equatable {
    var isOnline = true
    var simulateOffline = false
    var workStatus = ""
    var failureRatePercent = 0
    var latencyMs: Int64 = 0
    var stock: [StockRow] = []
    var forcedBarcode: String?

    /// ≈ `Pair<Product, Int>`.
    struct StockRow: Equatable, Identifiable {
        let product: Product
        let count: Int
        var id: String { product.barcode }
    }
}

/// Debug panel for watching the offline flow end to end. Talks to the mock backend and simulator directly --
/// it's tooling, not a feature, so no domain layer in between. ≈ Android's `SyncLabViewModel`.
@MainActor
@Observable
final class SyncLabViewModel {

    private(set) var uiState = SyncLabUiState()

    @ObservationIgnored let catalog: ProductCatalog
    @ObservationIgnored private let networkMonitor: SystemNetworkMonitorControl
    @ObservationIgnored private let scheduler: PosSyncScheduler
    @ObservationIgnored private let backend: MockBackend
    @ObservationIgnored private let scanSettings: ScanSimulatorSettings

    init(networkMonitor: SystemNetworkMonitorControl, scheduler: PosSyncScheduler, backend: MockBackend, scanSettings: ScanSimulatorSettings, catalog: ProductCatalog) {
        self.networkMonitor = networkMonitor
        self.scheduler = scheduler
        self.backend = backend
        self.scanSettings = scanSettings
        self.catalog = catalog
        refreshMock()
        uiState.forcedBarcode = scanSettings.forcedBarcode.value
        uiState.simulateOffline = networkMonitor.simulatingOffline
    }

    /// ≈ the big `combine(networkMonitor.isOnline, scheduler.observeStatus(), mockState, forcedBarcode)`.
    func observe() async {
        let online = networkMonitor.isOnline
        let work = scheduler.status.stream()
        let failure = backend.failureRatePercent.stream()
        let latency = backend.latencyMs.stream()
        let stock = backend.stock.stream()
        let forced = scanSettings.forcedBarcode.stream()
        await withTaskGroup(of: Void.self) { group in
            group.addTask { for await value in online { await self.set { $0.isOnline = value } } }
            group.addTask { for await value in work { await self.set { $0.workStatus = value } } }
            group.addTask { for await _ in failure { await self.refreshMock() } }
            group.addTask { for await _ in latency { await self.refreshMock() } }
            group.addTask { for await _ in stock { await self.refreshMock() } }
            group.addTask { for await value in forced { await self.set { $0.forcedBarcode = value } } }
        }
    }

    private func set(_ change: (inout SyncLabUiState) -> Void) { change(&uiState) }

    private func refreshMock() {
        uiState.failureRatePercent = backend.failureRatePercent.value
        uiState.latencyMs = backend.latencyMs.value
        uiState.stock = catalog.products.map { .init(product: $0, count: backend.stockOf($0.barcode)) }
    }

    func onSyncNow() { scheduler.requestSync() }
    func onFailureRateChange(_ percent: Int) { backend.setFailureRate(percent); refreshMock() }
    func onLatencyChange(_ ms: Int64) { backend.setLatency(ms); refreshMock() }
    func onAdjustStock(_ barcode: String, delta: Int) { backend.adjustStock(barcode, delta: delta); refreshMock() }
    func onResetStock() { backend.resetStock(); refreshMock() }
    func onForceScan(_ barcode: String?) { scanSettings.force(barcode); uiState.forcedBarcode = barcode }

    /// iOS-only: the Simulator has no airplane mode, so this fakes being offline.
    func onSimulateOfflineChange(_ offline: Bool) {
        networkMonitor.setSimulateOffline(offline)
        uiState.simulateOffline = offline
    }
}

/// A network monitor that can also fake being offline (the real one, or a fake in tests).
protocol SystemNetworkMonitorControl: NetworkMonitor {
    var simulatingOffline: Bool { get }
    func setSimulateOffline(_ offline: Bool)
}

extension SystemNetworkMonitor: SystemNetworkMonitorControl {}
