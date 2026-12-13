import SwiftUI

/// Debug panel for the offline flow ≈ Android's `SyncLabScreen`.
struct SyncLabScreen: View {
    @State var viewModel: SyncLabViewModel

    var body: some View {
        let state = viewModel.uiState
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Sync Lab").font(.title2.bold())

                Section(title: "Device") {
                    OnlineIndicator(isOnline: state.isOnline)
                    // iOS-only: the Simulator has no airplane mode, so this switch fakes it.
                    Toggle("Simulate offline", isOn: Binding(
                        get: { state.simulateOffline },
                        set: { viewModel.onSimulateOfflineChange($0) }
                    ))
                    Text("Or turn on airplane mode on a real device.").font(.caption)
                }

                Section(title: "Sync queue · \(PosSyncWorker.uniqueWorkName)") {
                    Text(state.workStatus)
                    Button("Sync now") { viewModel.onSyncNow() }.buttonStyle(.bordered)
                }

                Section(title: "Mock backend") {
                    Text("503 rate on v1/transactions: \(state.failureRatePercent)%")
                    // ≈ Slider(valueRange = 0f..100f, steps = 9)
                    Slider(value: Binding(
                        get: { Double(state.failureRatePercent) },
                        set: { viewModel.onFailureRateChange(Int($0.rounded())) }
                    ), in: 0...100, step: 10)
                    Text("Latency: \(state.latencyMs) ms")
                    Slider(value: Binding(
                        get: { Double(state.latencyMs) },
                        set: { viewModel.onLatencyChange(Int64($0)) }
                    ), in: 0...3000, step: 500)
                }

                Section(title: "Central stock") {
                    Text("Lower an item to 0 while offline, then sync -- that's the oversell conflict.").font(.caption)
                    ForEach(state.stock) { row in
                        HStack {
                            Text(row.product.name)
                            Spacer()
                            Button("−") { viewModel.onAdjustStock(row.product.barcode, delta: -1) }
                                .accessibilityLabel("Lower \(row.product.name) stock")
                            Text("\(row.count)").frame(minWidth: 28)
                            Button("+") { viewModel.onAdjustStock(row.product.barcode, delta: 1) }
                                .accessibilityLabel("Raise \(row.product.name) stock")
                        }
                        .buttonStyle(.bordered)
                    }
                    Button("Reset stock") { viewModel.onResetStock() }.buttonStyle(.bordered)
                }

                Section(title: "Scanner") {
                    Text("Source: simulated. Camera (VisionKit DataScanner) not wired yet.").font(.caption)
                    Text("Next scans return:")
                    ChipFlow {
                        Chip(label: "Random", selected: state.forcedBarcode == nil) { viewModel.onForceScan(nil) }
                        ForEach(viewModel.catalog.products, id: \.barcode) { product in
                            Chip(label: product.name, selected: state.forcedBarcode == product.barcode) { viewModel.onForceScan(product.barcode) }
                        }
                        Chip(label: "Unknown", selected: state.forcedBarcode == ScanSimulatorSettings.unknownBarcode) {
                            viewModel.onForceScan(ScanSimulatorSettings.unknownBarcode)
                        }
                    }
                }

                Section(title: "Payments") {
                    Text("Cash, card terminal, Stripe online and PayPal hit the mock v1/payments endpoint. " +
                         "PaymentSDK runs the real in-house SDK (sandbox). Real Stripe / PayPal SDKs aren't wired -- see the README.")
                        .font(.caption)
                }
            }
            .padding()
        }
        .task { await viewModel.observe() }
    }
}

/// A titled card ≈ the private `Section(title) { }` composable in SyncLabScreen.kt.
private struct Section<Content: View>: View {
    let title: String
    /// **`@ViewBuilder`** lets callers pass several views in a trailing `{ }` ≈ a `content: @Composable () -> Unit` slot.
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.bold())
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.gray.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }
}
