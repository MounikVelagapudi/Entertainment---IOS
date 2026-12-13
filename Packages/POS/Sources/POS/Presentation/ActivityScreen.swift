import SwiftUI

/// Every sale, with filters ≈ Android's `ActivityScreen`.
struct ActivityScreen: View {
    @State var viewModel: ActivityViewModel
    let onTransactionClick: @MainActor (String) -> Void

    var body: some View {
        let state = viewModel.uiState
        VStack(alignment: .leading, spacing: 8) {
            Text("Activity").font(.title2.bold())
            // Horizontal scrolling chips ≈ `LazyRow { items(ActivityFilter.entries) { FilterChip } }`.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ActivityFilter.allCases, id: \.self) { filter in
                        Chip(label: filter.label, selected: state.filter == filter) { viewModel.onFilterSelected(filter) }
                    }
                }
            }
            HStack(spacing: 8) {
                Button("Sync now") { viewModel.onSyncNow() }
                Button("Clear synced") { viewModel.onPruneSynced() }
            }
            .buttonStyle(.bordered)
            if let message = state.message { Text(message).font(.caption) }

            if state.transactions.isEmpty {
                Text("No sales here").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // **`List`** ≈ a LazyColumn with dividers and tap highlighting built in.
                List(state.transactions) { tx in
                    Button { onTransactionClick(tx.id) } label: { TransactionRow(tx: tx) }
                        .buttonStyle(.plain)
                }
                .listStyle(.plain)
            }
        }
        .padding()
        .task { await viewModel.observe() }
    }
}

private struct TransactionRow: View {
    let tx: Transaction

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(tx.id.prefix(8)) · \(tx.createdAtMillis.formatTime())").font(.callout.monospaced())
                Text("\(tx.lines.reduce(0) { $0 + $1.quantity }) items · \(tx.paymentMethod.label)" + (tx.statusReason.map { " · \($0)" } ?? ""))
                    .font(.caption)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text(tx.totalCents.formatCents())
                StatusChip(status: tx.status)
            }
        }
        .contentShape(Rectangle()) // whole row is tappable ≈ Modifier.clickable on the full Row
        .padding(.vertical, 4)
    }
}
