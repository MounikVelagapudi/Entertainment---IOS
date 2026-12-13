import SwiftUI

/// Pick a payment method and pay ≈ Android's POS `CheckoutScreen`.
struct CheckoutScreen: View {
    let state: PosUiState
    let onPaymentMethodSelected: @MainActor (PaymentMethod) -> Void
    let onTestCardSelected: @MainActor (TestCard) -> Void
    let onPayClick: @MainActor () -> Void
    let onPayPalApproved: @MainActor () -> Void
    let onPayPalCancelled: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Checkout").font(.title2.bold())
                Spacer()
                OnlineIndicator(isOnline: state.isOnline)
            }
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(state.cart, id: \.product.barcode) { line in
                        HStack {
                            Text("\(line.quantity) × \(line.product.name)")
                            Spacer()
                            Text(line.lineTotalCents.formatCents())
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity)
            Divider()
            HStack {
                Text("Total").font(.title3)
                Spacer()
                Text(state.totalCents.formatCents()).font(.title3.bold())
            }

            Text("Payment method").font(.subheadline.bold())
            ChipFlow {
                ForEach(PaymentMethod.allCases, id: \.self) { method in
                    Chip(label: method.label, selected: state.paymentMethod == method) { onPaymentMethodSelected(method) }
                        .disabled(!state.isAvailable(method) || state.isPaying)
                        .accessibilityIdentifier("pos_method_\(method.rawValue)")
                }
            }
            Text(methodHint).font(.caption).foregroundStyle(.secondary)

            if state.paymentMethod == .cardTerminal || state.paymentMethod == .stripeOnline {
                Text("Test card").font(.subheadline.bold())
                ChipFlow {
                    ForEach(TestCard.allCases, id: \.self) { card in
                        Chip(label: card.label, selected: state.testCard == card) { onTestCardSelected(card) }
                            .disabled(state.isPaying)
                    }
                }
            }

            if let error = state.paymentError {
                Text(error).foregroundStyle(.red)
            }

            Button(action: onPayClick) {
                Group {
                    if state.isPaying { ProgressView() } else { Text("Pay \(state.totalCents.formatCents()) · \(state.paymentMethod.label)") }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(state.cart.isEmpty || state.isPaying || !state.isAvailable(state.paymentMethod))
            .accessibilityIdentifier("pos_pay")
        }
        .padding()
        // Stands in for the PayPal approval sheet / browser redirect ≈ the AlertDialog.
        // **`.alert(isPresented:)`** shows while the binding is true.
        .alert("PayPal (simulated)", isPresented: Binding(
            get: { state.awaitingPayPalApproval },
            set: { if !$0 && state.awaitingPayPalApproval { onPayPalCancelled() } }
        )) {
            Button("Approve") { onPayPalApproved() }
            Button("Cancel", role: .cancel) { onPayPalCancelled() }
        } message: {
            Text("Buyer approves \(state.totalCents.formatCents()) to Entertainment Snacks?")
        }
    }

    private var methodHint: String {
        if !state.isOnline && state.paymentMethod == .cardTerminal {
            return "Offline: card is approved on the terminal and forwarded when back online. A decline then can't be undone."
        }
        if !state.isOnline { return "Offline: Stripe online and PayPal need a connection." }
        return switch state.paymentMethod {
        case .cash: "No gateway. Refunds come out of the drawer."
        case .cardTerminal: "Card-present (Stripe Terminal style). Works offline."
        case .stripeOnline: "Card-not-present (Stripe PaymentSheet style)."
        case .paypal: "Buyer approves in PayPal, then we capture."
        case .paymentSDK: "Opens PaymentSDK's secure checkout. Card details never touch the POS."
        }
    }
}

/// A selectable pill ≈ Material's `FilterChip`.
struct Chip: View {
    let label: String
    let selected: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            Text(label).font(.subheadline)
        }
        .buttonStyle(.bordered)
        .tint(selected ? .accentColor : .secondary)
        .accessibilityAddTraits(selected ? .isSelected : []) // VoiceOver says "selected" ≈ Modifier.selectable(selected)
    }
}

/// Lays chips out left to right, wrapping to new lines ≈ Compose's `FlowRow`.
/// A custom **`Layout`** ≈ a custom `Layout { measurables, constraints -> }` composable.
struct ChipFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(width: bounds.width, subviews: subviews) {
            for (index, x) in row.items {
                subviews[index].place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + row.y), proposal: .unspecified)
            }
        }
    }

    private struct Row { var items: [(Int, CGFloat)] = []; var y: CGFloat = 0; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if rows[rows.count - 1].width + size.width > width, !rows[rows.count - 1].items.isEmpty {
                let last = rows[rows.count - 1]
                rows.append(Row(y: last.y + last.height + spacing))
            }
            let x = rows[rows.count - 1].items.isEmpty ? 0 : rows[rows.count - 1].width + spacing
            rows[rows.count - 1].items.append((index, x))
            rows[rows.count - 1].width = x + size.width
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows
    }
}

#Preview {
    CheckoutScreen(
        state: PosUiState(
            cart: [
                CartLine(product: Product(barcode: "1", name: "Popcorn (L)", priceCents: 899), quantity: 2),
                CartLine(product: Product(barcode: "2", name: "Soda (M)", priceCents: 499), quantity: 1),
            ],
            isOnline: false
        ),
        onPaymentMethodSelected: { _ in }, onTestCardSelected: { _ in }, onPayClick: {},
        onPayPalApproved: {}, onPayPalCancelled: {}
    )
}
