/// Shared offline-first plumbing ≈ Android's `OfflineFirstCache<Entity, Domain>`.
///
/// SwiftData is the main store; an in-memory buffer is the fail-safe once `StorageHealthMonitor` says storage is
/// broken. The repository owns the network call -- `persist` gets an already-fetched list, and `observe` / `getById`
/// never touch the network.
///
/// Not ported: Android's "recreate the database once after a corrupt-file error". SwiftData has no
/// `SQLiteDatabaseCorruptException` equivalent to detect, so every storage error goes straight to the RAM buffer.
final class OfflineFirstCache<Domain: Sendable & Equatable>: Sendable {

    private let dao: any OfflineCacheDao
    private let health: StorageHealthMonitor
    private let list: MovieList
    private let toDomain: @Sendable (MovieRecord) -> Domain
    private let toRecord: @Sendable (Domain, Int) -> MovieRecord
    private let domainId: @Sendable (Domain) -> Int

    private let ramBackupBuffer = StateStream<[Domain]>([])
    /// Set by the repo on a failed network call; `persist` clears it ≈ `val lastError = MutableStateFlow<AppError?>`.
    let lastError = StateStream<AppError?>(nil)

    init(
        dao: any OfflineCacheDao,
        health: StorageHealthMonitor,
        list: MovieList,
        toDomain: @escaping @Sendable (MovieRecord) -> Domain,
        toRecord: @escaping @Sendable (Domain, Int) -> MovieRecord,
        domainId: @escaping @Sendable (Domain) -> Int
    ) {
        self.dao = dao
        self.health = health
        self.list = list
        self.toDomain = toDomain
        self.toRecord = toRecord
        self.domainId = domainId
    }

    /// Loading / Success / Error, re-emitted whenever storage, the RAM buffer, the health flag or `lastError` change
    /// ≈ `observe(): Flow<Resource<List<Domain>>>` (`flatMapLatest` + `combine(lastError)`).
    func observe() -> AsyncStream<Resource<[Domain]>> {
        let triggers = [dao.changes.stream { $0 }, ramBackupBuffer.stream { $0.count }, health.compromised.stream { $0 ? 1 : 0 }, lastError.stream { $0 == nil ? 0 : 1 }]
        // Every trigger pokes one "something changed" stream ≈ `combine(...)` of all the inputs.
        let (merged, poke) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        return AsyncStream { continuation in
            let feeders = triggers.map { trigger in Task { for await _ in trigger { poke.yield() } } }
            let reader = Task { [self] in
                var last: Resource<[Domain]>?
                for await _ in merged {
                    let resource = await currentResource()
                    if resource != last { // ≈ distinctUntilChanged()
                        last = resource
                        continuation.yield(resource)
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                feeders.forEach { $0.cancel() }
                reader.cancel()
                poke.finish()
            }
        }
    }

    /// Call only after a successful fetch ≈ `persist(items)`.
    func persist(_ items: [Domain]) async {
        if !health.isCompromised {
            do {
                let offset = try await dao.count(list) // new rows continue after the existing ones (paging)
                try await dao.addDataToCache(list, items.enumerated().map { toRecord($1, offset + $0) })
            } catch {
                health.reportFailure(error)
            }
        }
        // Storage was already broken, or the write above just broke it: the user still needs the data.
        if health.isCompromised {
            ramBackupBuffer.set(items)
        }
        lastError.set(nil)
    }

    /// Detail-screen lookup, no network ≈ `getById(id)`.
    func getById(_ id: Int) async -> Domain? {
        if health.isCompromised { return ramBackupBuffer.value.first { domainId($0) == id } }
        do {
            return try await dao.findById(list, id: id).map(toDomain)
        } catch {
            health.reportFailure(error)
            return ramBackupBuffer.value.first { domainId($0) == id }
        }
    }

    private func currentResource() async -> Resource<[Domain]> {
        var items: [Domain]
        if health.isCompromised {
            items = ramBackupBuffer.value
        } else {
            do {
                items = try await dao.observeAllNow(list).map(toDomain)
            } catch {
                health.reportFailure(error)
                items = ramBackupBuffer.value
            }
        }
        // Show cached data even if the latest refresh failed -- that's the point of offline-first.
        if !items.isEmpty { return .success(items) }
        if let error = lastError.value { return .error(error.description) }
        return .loading
    }
}
