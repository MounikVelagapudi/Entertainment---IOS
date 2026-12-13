// DATA › Repository ≈ Android's `PopularMoviesRepoImpl`.
// Flow:  HomeScreenAPI (DTO) → PopularMovieDataMapper (→ Domain) → OfflineFirstCache (PopularRecordMapper ⇄ database)
// The screen only ever READS the cache; a refresh writes into it (offline-first).

struct PopularMoviesRepoImpl: PopularMoviesRepo {
    let api: any HomeScreenAPI
    let mapper = PopularMovieDataMapper()
    let recordMapper = PopularRecordMapper()
    let cache: OfflineFirstCache<PopularMovie>

    init(api: any HomeScreenAPI, dao: any OfflineCacheDao, health: StorageHealthMonitor) {
        self.api = api
        // `[recordMapper]` captures a copy for the closures ≈ passing the mapper into the cache.
        cache = OfflineFirstCache(dao: dao, health: health, list: .popular,
                                  toDomain: { [recordMapper] in recordMapper.toDomain($0) },
                                  toRecord: { [recordMapper] in recordMapper.toRecord($0, sortOrder: $1) },
                                  domainId: { $0.id })
    }

    func observePopularMovies() -> AsyncStream<Resource<PopularMoviesDomainModel>> {
        cache.observe().mapStream { resource in
            resource.map { PopularMoviesDomainModel(page: 0, results: $0, totalPages: 0, totalResults: $0.count) }
        }
    }

    func refreshPopularMovies(page: Int) async -> AppResult<PopularMoviesDomainModel> {
        let result = await SafeNetwork.mappedAPICall(mapper: mapper) { [api] in try await api.getPopularMovies(page: page) }
        switch result {
        case .success(let model): await cache.persist(model.results)
        case .error(let error), .failure(let error):
            // Cache untouched, so old data stays visible. A cancelled refresh isn't a failure: don't record it.
            if !error.isCancellation { cache.lastError.set(error) }
        }
        return result
    }

    func getById(_ id: Int) async -> PopularMovie? { await cache.getById(id) }
}
