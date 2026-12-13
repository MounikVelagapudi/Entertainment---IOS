// DATA › Repository ≈ Android's `TrendingRepoImpl`.
// Flow:  HomeScreenAPI (DTO) → TrendingDataMapper (→ Domain) → OfflineFirstCache (TrendingRecordMapper ⇄ database)
// The screen only ever READS the cache; a refresh writes into it (offline-first).

struct TrendingRepoImpl: TrendingRepo {
    let api: any HomeScreenAPI
    let mapper = TrendingDataMapper()
    let recordMapper = TrendingRecordMapper()
    let cache: OfflineFirstCache<TrendingMovie>

    init(api: any HomeScreenAPI, dao: any OfflineCacheDao, health: StorageHealthMonitor) {
        self.api = api
        // `[recordMapper]` captures a copy for the closures ≈ passing the mapper into the cache.
        cache = OfflineFirstCache(dao: dao, health: health, list: .trending,
                                  toDomain: { [recordMapper] in recordMapper.toDomain($0) },
                                  toRecord: { [recordMapper] in recordMapper.toRecord($0, sortOrder: $1) },
                                  domainId: { $0.id })
    }

    func observe() -> AsyncStream<Resource<TrendingMoviesDomainModel>> {
        cache.observe().mapStream { resource in
            resource.map { TrendingMoviesDomainModel(page: 0, results: $0, totalPages: 0, totalResults: $0.count) }
        }
    }

    func refreshTrendingMovie() async -> AppResult<TrendingMoviesDomainModel> {
        let result = await SafeNetwork.mappedAPICall(mapper: mapper) { [api] in try await api.getTrendingMovies() }
        switch result {
        case .success(let model): await cache.persist(model.results)
        case .error(let error), .failure(let error):
            // Cache untouched, so old data stays visible. A cancelled refresh isn't a failure: don't record it.
            if !error.isCancellation { cache.lastError.set(error) }
        }
        return result
    }

    func getById(_ id: Int) async -> TrendingMovie? { await cache.getById(id) }
}
