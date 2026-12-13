import Observation

/// One sale: receipt after checkout, or detail from Activity. ≈ Android's `TransactionDetailViewModel`.
/// The id comes straight in through `init` ≈ reading `ARG_ID` from `SavedStateHandle`.
@MainActor
@Observable
final class TransactionDetailViewModel {

    /// Straight off the database, so the screen flips PENDING -> SYNCED live when the worker lands.
    private(set) var transaction: Transaction?
    private(set) var events: [TransactionEvent] = []
    private(set) var isResolving = false
    private(set) var message: String?

    @ObservationIgnored let id: String
    @ObservationIgnored private let repository: any PosRepository
    @ObservationIgnored private let resolver: ConflictResolver

    init(id: String, repository: any PosRepository, resolver: ConflictResolver) {
        self.id = id
        self.repository = repository
        self.resolver = resolver
    }

    /// Call from `.task { }` ≈ `stateIn(viewModelScope, WhileSubscribed)` for both flows.
    func observe() async {
        let transactions = repository.observeTransaction(id: id)
        let events = repository.observeEvents(id: id)
        await withTaskGroup(of: Void.self) { group in
            group.addTask { for await value in transactions { await self.setTransaction(value) } }
            group.addTask { for await value in events { await self.setEvents(value) } }
        }
    }

    private func setTransaction(_ value: Transaction?) { transaction = value }
    private func setEvents(_ value: [TransactionEvent]) { events = value }

    @discardableResult
    func onVoidAndRefund() -> Task<Void, Never>? {
        resolve { [resolver] tx in
            switch try await resolver.voidAndRefund(tx) {
            case .refunded(let reference): self.message = "Refunded (\(reference))"
            case .error(let message): self.message = message
            }
        }
    }

    @discardableResult
    func onManagerOverride() -> Task<Void, Never>? {
        resolve { [resolver] in try await resolver.managerOverride($0) }
    }

    @discardableResult
    func onShipToHome() -> Task<Void, Never>? {
        resolve { [resolver] in try await resolver.shipToHome($0) }
    }

    /// One resolution at a time; extra taps are ignored.
    private func resolve(_ action: @escaping (Transaction) async throws -> Void) -> Task<Void, Never>? {
        guard let tx = transaction, !isResolving else { return nil }
        isResolving = true
        message = nil
        return Task {
            // **`defer`** runs when the block ends, however it ends ≈ `finally { }`.
            defer { isResolving = false }
            do {
                try await action(tx)
            } catch {
                message = "Couldn't resolve: \(error)"
            }
        }
    }
}
