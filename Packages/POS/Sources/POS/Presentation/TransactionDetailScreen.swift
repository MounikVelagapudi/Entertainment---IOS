import SwiftUI

/// Owns the view model for one sale ≈ Android's `TransactionDetailRoute` (hiltViewModel + collectAsState).
struct TransactionDetailRoute: View {
    let isReceipt: Bool
    let onNewSale: @MainActor () -> Void
    /// `@State` keeps the same view model while this screen is on the stack ≈ a ViewModel scoped to the nav entry.
    @State private var viewModel: TransactionDetailViewModel

    init(viewModel: TransactionDetailViewModel, isReceipt: Bool, onNewSale: @escaping @MainActor () -> Void) {
        _viewModel = State(initialValue: viewModel) // `_viewModel` is the State wrapper itself
        self.isReceipt = isReceipt
        self.onNewSale = onNewSale
    }

    var body: some View {
        TransactionDetailScreen(
            transaction: viewModel.transaction,
            events: viewModel.events,
            isReceipt: isReceipt,
            isResolving: viewModel.isResolving,
            message: viewModel.message,
            onNewSale: onNewSale,
            onVoidAndRefund: { viewModel.onVoidAndRefund() },
            onManagerOverride: { viewModel.onManagerOverride() },
            onShipToHome: { viewModel.onShipToHome() }
        )
        .task { await viewModel.observe() } // ≈ collecting while visible
    }
}

/// Receipt (after a sale) or detail (from Activity) ≈ `TransactionDetailScreen`.
struct TransactionDetailScreen: View {
    let transaction: Transaction?
    let events: [TransactionEvent]
    let isReceipt: Bool
    let isResolving: Bool
    let message: String?
    let onNewSale: @MainActor () -> Void
    let onVoidAndRefund: @MainActor () -> Void
    let onManagerOverride: @MainActor () -> Void
    let onShipToHome: @MainActor () -> Void

    var body: some View {
        if let transaction {
            VStack(spacing: 12) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(isReceipt ? "Sale complete" : "Sale").font(.title2.bold())
                            Spacer()
                            StatusChip(status: transaction.status)
                        }
                        Text("Local ID \(transaction.id.prefix(8)) · \(transaction.createdAtMillis.formatTime())")
                            .font(.caption.monospaced())

                        SyncStatusCard(transaction: transaction, isResolving: isResolving,
                                       onVoidAndRefund: onVoidAndRefund, onManagerOverride: onManagerOverride, onShipToHome: onShipToHome)
                        if let message { Text(message) }

                        PaymentCard(transaction: transaction)

                        ForEach(transaction.lines, id: \.product.barcode) { line in
                            HStack {
                                Text("\(line.quantity) × \(line.product.name)")
                                Spacer()
                                Text(line.lineTotalCents.formatCents())
                            }
                        }
                        Divider()
                        HStack {
                            Text("Total").font(.headline)
                            Spacer()
                            Text(transaction.totalCents.formatCents()).font(.headline)
                        }

                        Text("Timeline").font(.subheadline.bold()).padding(.top, 4)
                        ForEach(Array(events.enumerated()), id: \.offset) { _, event in
                            HStack(alignment: .top, spacing: 8) {
                                Text(event.atMillis.formatTime()).font(.caption.monospaced())
                                VStack(alignment: .leading) {
                                    Text(event.type).font(.footnote.weight(.semibold))
                                    if let detail = event.detail { Text(detail).font(.caption) }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if isReceipt {
                    Button(action: onNewSale) { Text("New sale").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("pos_new_sale")
                }
            }
            .padding()
        } else {
            ProgressView() // ≈ CircularProgressIndicator while the row loads
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct SyncStatusCard: View {
    let transaction: Transaction
    let isResolving: Bool
    let onVoidAndRefund: @MainActor () -> Void
    let onManagerOverride: @MainActor () -> Void
    let onShipToHome: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text).font(.callout)
            if transaction.status == .conflict {
                // Customer has likely left with the goods -- these are compensating actions.
                ChipFlow {
                    Button("Void & refund", action: onVoidAndRefund).accessibilityIdentifier("pos_void")
                    Button("Ship to home", action: onShipToHome)
                    Button("Manager override", action: onManagerOverride)
                }
                .buttonStyle(.bordered)
                .disabled(isResolving)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 12)) // ≈ Card(containerColor = ...)
        .accessibilityIdentifier("pos_sync_status")
    }

    private var color: Color {
        switch transaction.status {
        case .awaitingPayment, .conflict, .failed: .red
        case .pending: .purple
        case .synced: .blue
        case .voided, .shipToHome: .gray
        }
    }

    private var text: String {
        switch transaction.status {
        case .awaitingPayment:
            "Charge never completed on this device. Reconcile with the gateway using this sale's idempotency key " +
                "before retrying -- the card may or may not have been charged."
        case .pending:
            "Saved on device. Uploads automatically when online." + (transaction.managerOverride ? " Manager override applied." : "")
        case .synced:
            "Server ref \(transaction.serverReference ?? "")"
        case .conflict:
            "\(transaction.conflictItemName ?? "An item") sold out while this terminal was offline " +
                "(\(transaction.statusReason ?? "")). Pick how to make it right:"
        case .failed:
            "Backend rejected this sale (\(transaction.statusReason ?? ""))."
        case .voided:
            "Voided and refunded after a stock conflict. Kept for audit."
        case .shipToHome:
            "Conflict resolved: shipping from the distribution center."
        }
    }
}

private struct PaymentCard: View {
    let transaction: Transaction

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Payment").font(.subheadline.bold())
            Text(summary)
            if let reference = transaction.paymentReference {
                Text(reference).font(.caption.monospaced())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.gray.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }

    private var summary: String {
        var text = transaction.paymentMethod.label
        if let last4 = transaction.cardLast4 { text += " ···\(last4)" }
        let status = switch transaction.paymentStatus {
        case .none: "not charged"
        case .approved: "approved"
        case .storedOffline: "approved offline, not yet forwarded"
        case .declined: "declined when forwarded"
        case .refunded: "refunded"
        }
        return text + " · " + status
    }
}

#Preview {
    TransactionDetailScreen(
        transaction: Transaction(
            id: "3f2a9c1e-0000-0000-0000-000000000000",
            lines: [CartLine(product: Product(barcode: "490000000016", name: "Hot Dog", priceCents: 599), quantity: 1)],
            totalCents: 599, createdAtMillis: 0, status: .conflict, serverReference: nil,
            statusReason: "INVENTORY_EXHAUSTED", conflictBarcode: "490000000016",
            paymentMethod: .cardTerminal, paymentStatus: .approved, paymentReference: "pi_3f2a9c1e0000", cardLast4: "4242"
        ),
        events: [
            TransactionEvent(atMillis: 0, type: "CREATED", detail: "Card (terminal)"),
            TransactionEvent(atMillis: 1000, type: "PAYMENT_STORED_OFFLINE", detail: "···4242"),
            TransactionEvent(atMillis: 9000, type: "CONFLICT", detail: "INVENTORY_EXHAUSTED"),
        ],
        isReceipt: true, isResolving: false, message: nil,
        onNewSale: {}, onVoidAndRefund: {}, onManagerOverride: {}, onShipToHome: {}
    )
}
