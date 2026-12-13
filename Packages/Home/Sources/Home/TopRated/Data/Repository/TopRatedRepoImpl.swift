// DATA › Repository ≈ Android's `TopRatedRepoImpl`.
// Flow:  HomeScreenAPI (DTO) → TopRatedDataMapper (→ Domain) → OfflineFirstCache (TopRatedRecordMapper ⇄ database)
// The screen only ever READS the cache; a refresh writes into it (offline-first).

struct TopRatedRepoImpl: TopRatedRepo {
    let api: any HomeScreenAPI
    let mapper = TopRatedDataMapper()
    let recordMapper = TopRatedRecordMapper()
    let cache: OfflineFirstCache<TopRatedMovie>

    init(api: any HomeScreenAPI, dao: any OfflineCacheDao, health: StorageHealthMonitor) {
        self.api = api
        // `[recordMapper]` captures a copy for the closures ≈ passing the mapper into the cache.
        cache = OfflineFirstCache(dao: dao, health: health, list: .topRated,
                                  toDomain: { [recordMapper] in recordMapper.toDomain($0) },
                                  toRecord: { [recordMapper] in recordMapper.toRecord($0, sortOrder: $1) },
                                  domainId: { $0.id })
    }

    func observeTopRated() -> AsyncStream<Resource<TopRatedDomainModel>> {
        cache.observe().mapStream { resource in
            resource.map { TopRatedDomainModel(page: 0, results: $0, totalPages: 0, totalResults: $0.count) }
        }
    }

    func refreshTopRatedAPI(page: Int) async -> AppResult<TopRatedDomainModel> {
        let result = await SafeNetwork.mappedAPICall(mapper: mapper) { [api] in try await api.getTopRatedMovie(page: page) }
        switch result {
        case .success(let model): await cache.persist(model.results)
        case .error(let error), .failure(let error):
            // Cache untouched, so old data stays visible. A cancelled refresh isn't a failure: don't record it.
            if !error.isCancellation { cache.lastError.set(error) }
        }
        return result
    }

    func getById(_ id: Int) async -> TopRatedMovie? { await cache.getById(id) }
}
