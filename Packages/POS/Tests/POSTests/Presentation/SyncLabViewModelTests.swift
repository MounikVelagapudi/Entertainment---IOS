// PRESENTATION: the Sync Lab debug screen (simulate offline, failures, latency) ≈ Android's `SyncLabViewModelTest`.

import Foundation
import Testing
@testable import POS

/// ≈ `SyncLabViewModelTest`.
@MainActor
@Suite struct SyncLabViewModelTests {
    let network = FakeNetworkMonitor()
    let backend = MockBackend()
    let settings = ScanSimulatorSettings()
    let runs = StateStream(0)
    let scheduler: PosSyncScheduler

    init() {
        scheduler = PosSyncScheduler(networkMonitor: network) { [runs] _ in runs.update { $0 += 1 }; return .success }
    }

    private func viewModel() -> SyncLabViewModel {
        SyncLabViewModel(networkMonitor: network, scheduler: scheduler, backend: backend, scanSettings: settings, catalog: ProductCatalog())
    }

    @Test func `given default mock settings then state mirrors backend and lists every catalog item`() {
        let state = viewModel().uiState
        #expect(state.failureRatePercent == 20 && state.latencyMs == 800)
        #expect(state.stock.count == 6 && state.stock.first { $0.product.barcode == MockBackend.hotDogBarcode }?.count == 1)
    }

    @Test func `given failure rate and latency changes then they are clamped and picked up`() {
        let vm = viewModel()
        vm.onFailureRateChange(150)
        vm.onLatencyChange(1500)
        #expect(vm.uiState.failureRatePercent == 100 && backend.failureRatePercent.value == 100)
        #expect(vm.uiState.latencyMs == 1500 && backend.latencyMs.value == 1500)
    }

    @Test func `given stock adjustments then the list updates and reset restores the seed`() {
        let vm = viewModel()
        vm.onAdjustStock(MockBackend.hotDogBarcode, delta: -1)
        #expect(vm.uiState.stock.first { $0.product.barcode == MockBackend.hotDogBarcode }?.count == 0)
        vm.onResetStock()
        #expect(vm.uiState.stock.first { $0.product.barcode == MockBackend.hotDogBarcode }?.count == 1)
    }

    @Test func `given a forced scan then settings and state both carry it until cleared`() {
        let vm = viewModel()
        vm.onForceScan(MockBackend.hotDogBarcode)
        #expect(vm.uiState.forcedBarcode == MockBackend.hotDogBarcode && settings.forcedBarcode.value == MockBackend.hotDogBarcode)
        vm.onForceScan(nil)
        #expect(vm.uiState.forcedBarcode == nil && settings.forcedBarcode.value == nil)
    }

    @Test func `given worker and network changes then state follows them`() async {
        let vm = viewModel()
        let observing = Task { await vm.observe() }
        defer { observing.cancel() }
        vm.onSimulateOfflineChange(true)
        await eventually { !vm.uiState.isOnline && vm.uiState.simulateOffline }
        vm.onSyncNow()
        await eventually { vm.uiState.workStatus.hasPrefix("ENQUEUED") }
        vm.onSimulateOfflineChange(false)
        await eventually { vm.uiState.workStatus == "SUCCEEDED · 0 in chain" }
        #expect(runs.value == 1)
    }
}
