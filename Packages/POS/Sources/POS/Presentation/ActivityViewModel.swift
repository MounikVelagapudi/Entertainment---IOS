import Observation

/// ≈ Android's `enum class ActivityFilter(val label, val statuses)`. `statuses == nil` means "everything".
enum ActivityFilter: CaseIterable, Sendable {
    case all, attention, pending, synced, resolved

    var label: String {
        switch self {
        case .all: "All"
        case .attention: "Needs attention"
        case .pending: "Pending"
        case .synced: "Synced"
        case .resolved: "Resolved"
        }
    }

    var statuses: Set<SyncStatus>? {
        switch self {
        case .all: nil
        case .attention: [.conflict, .failed, .awaitingPayment]
        case .pending: [.pending]
        case .synced: [.synced]
        case .resolved: [.voided, .shipToHome]
        }
    }
}

/// ≈ `data class ActivityUiState`.
struct ActivityUiState: Equatable {
    var filter: ActivityFilter = .all
    var transactions: [Transaction] = []
    var message: String?
}

/// The sales list. ≈ Android's `ActivityViewModel`.
@MainActor
@Observable
final class ActivityViewModel {

    /// What the screen shows: the filter applied to every sale ≈ the `combine(filter, observeAll(), message)`.
    var uiState: ActivityUiState {
        ActivityUiState(
            filter: filter,
            transactions: filter.statuses.map { statuses in all.filter { statuses.contains($0.status) } } ?? all,
            message: message
        )
    }

    private var filter: ActivityFilter = .all
    private var all: [Transaction] = []
    private var message: String?
    @ObservationIgnored private let repository: any PosRepository

    init(repository: any PosRepository) {
        self.repository = repository
    }

    /// Keeps `all` in step with the database while the screen is visible. Call from `.task { }`.
    func observe() async {
        for await transactions in repository.observeAll() { all = transactions }
    }

    func onFilterSelected(_ selected: ActivityFilter) { filter = selected }

    func onSyncNow() {
        repository.syncPending()
        message = "Sync requested -- runs once online"
    }

    @discardableResult
    func onPruneSynced() -> Task<Void, Never> {
        Task {
            let removed = (try? await repository.pruneSynced()) ?? 0
            message = "Removed \(removed) synced sales"
        }
    }
}
