import SwiftUI

/// Scan items into the cart ≈ Android's `ScannerScreen`. Stateless: everything comes in through `state` and callbacks
/// (≈ state hoisting). The callbacks are `@MainActor` because SwiftUI calls them on the main thread.
struct ScannerScreen: View {
    let state: PosUiState
    let onScanClick: @MainActor () -> Void
    let onManualEntry: @MainActor (String) -> Void
    let onIncrement: @MainActor (String) -> Void
    let onDecrement: @MainActor (String) -> Void
    let onCheckoutClick: @MainActor () -> Void
    let onActivityClick: @MainActor () -> Void
    let onSyncLabClick: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) { // ≈ Column
            HStack {
                Text("Point of Sale").font(.title2.bold())
                Spacer()
                OnlineIndicator(isOnline: state.isOnline)
            }
            HStack(spacing: 8) {
                Button(activityLabel, action: onActivityClick)
                    .buttonStyle(.bordered) // ≈ AssistChip
                    .accessibilityIdentifier("pos_activity") // ≈ Modifier.testTag("pos_activity")
                Button("Sync Lab", action: onSyncLabClick)
                    .accessibilityIdentifier("pos_sync_lab")
            }
            .font(.subheadline)

            Viewfinder(isScanning: state.isScanning)

            HStack(spacing: 8) {
                Button(action: onScanClick) {
                    Group {
                        if state.isScanning { ProgressView() } else { Text("Scan item") }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent) // ≈ a filled Material Button
                .disabled(state.isScanning)
                .accessibilityIdentifier("pos_scan")

                ManualEntry(onSubmit: onManualEntry)
            }

            if let message = state.scanMessage {
                Text(message).font(.callout).frame(maxWidth: .infinity)
            }
            Divider()

            if state.cart.isEmpty {
                Text("Cart is empty").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // **`ScrollView` + `LazyVStack`** ≈ `LazyColumn`; `ForEach(..., id:)` ≈ `items(list, key = { })`.
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(state.cart, id: \.product.barcode) { line in
                            CartRow(line: line, onIncrement: onIncrement, onDecrement: onDecrement)
                        }
                    }
                }
                .frame(maxHeight: .infinity) // ≈ Modifier.weight(1f)
            }

            Button(action: onCheckoutClick) {
                Text("Checkout · \(state.itemCount) items · \(state.totalCents.formatCents())").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(state.cart.isEmpty)
            .accessibilityIdentifier("pos_checkout")
        }
        .padding()
    }

    private var activityLabel: String {
        var label = "Activity"
        if state.pendingSyncCount > 0 { label += " · \(state.pendingSyncCount) pending" }
        if state.needsAttentionCount > 0 { label += " · \(state.needsAttentionCount) need attention" }
        return label
    }
}

/// Keyed barcode entry ≈ `ManualEntry` (OutlinedTextField + "Add").
private struct ManualEntry: View {
    let onSubmit: @MainActor (String) -> Void
    /// **`@State`** ≈ `rememberSaveable { mutableStateOf("") }`: state owned by this view.
    @State private var code = ""

    var body: some View {
        HStack(spacing: 6) {
            TextField("Barcode", text: $code) // `$code` = a **`Binding`** (read + write) ≈ value + onValueChange
                .textFieldStyle(.roundedBorder)
                #if os(iOS)
                .keyboardType(.numberPad) // ≈ KeyboardType.Number
                #endif
                .onChange(of: code) { _, new in
                    let digits = new.filter(\.isNumber) // ≈ `it.filter(Char::isDigit)`
                    if digits != new { code = digits }
                }
                .onSubmit(submit) // ≈ KeyboardActions(onDone = ...)
                .accessibilityIdentifier("pos_manual_entry")
            Button("Add", action: submit)
                .buttonStyle(.bordered)
                .disabled(code.isEmpty)
        }
    }

    private func submit() {
        onSubmit(code)
        code = ""
    }
}

/// Fake camera preview -- a dark box with a sweeping line while "scanning" ≈ `Viewfinder` with `rememberInfiniteTransition`.
private struct Viewfinder: View {
    let isScanning: Bool
    @State private var sweep = false

    var body: some View {
        // **`GeometryReader`** gives the box's size ≈ `BoxWithConstraints` (`maxHeight`).
        GeometryReader { geometry in
            ZStack(alignment: .top) { // ≈ Box(contentAlignment = TopCenter)
                RoundedRectangle(cornerRadius: 12).fill(Color(red: 0.11, green: 0.11, blue: 0.12))
                RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor, lineWidth: 2)
                if isScanning {
                    Rectangle().fill(.red).frame(height: 2)
                        .offset(y: sweep ? geometry.size.height - 2 : 0)
                        // ≈ infiniteRepeatable(tween(900, LinearEasing), RepeatMode.Reverse)
                        .animation(.linear(duration: 0.9).repeatForever(autoreverses: true), value: sweep)
                        .onAppear { sweep = true }
                        .onDisappear { sweep = false }
                } else {
                    Text("Simulated scanner · camera not wired")
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(maxHeight: .infinity)
                }
            }
        }
        .frame(height: 140)
        .accessibilityLabel(isScanning ? "Scanning" : "Simulated scanner")
    }
}

private struct CartRow: View {
    let line: CartLine
    let onIncrement: @MainActor (String) -> Void
    let onDecrement: @MainActor (String) -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(line.product.name)
                Text(line.product.priceCents.formatCents()).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("−") { onDecrement(line.product.barcode) }
                .buttonStyle(.bordered)
                .accessibilityLabel("Remove one \(line.product.name)")
            Text("\(line.quantity)").padding(.horizontal, 4)
            Button("+") { onIncrement(line.product.barcode) }
                .buttonStyle(.bordered)
                .accessibilityLabel("Add one \(line.product.name)")
            Text(line.lineTotalCents.formatCents())
                .frame(minWidth: 72, alignment: .trailing)
        }
        .padding(.vertical, 6)
    }
}

// **`#Preview`** ≈ `@Preview @Composable`.
#Preview {
    ScannerScreen(
        state: PosUiState(
            cart: [CartLine(product: Product(barcode: "1", name: "Popcorn (L)", priceCents: 899), quantity: 2)],
            scanMessage: "Added Popcorn (L)",
            isOnline: false,
            pendingSyncCount: 2,
            needsAttentionCount: 1
        ),
        onScanClick: {}, onManualEntry: { _ in }, onIncrement: { _ in }, onDecrement: { _ in },
        onCheckoutClick: {}, onActivityClick: {}, onSyncLabClick: {}
    )
}
