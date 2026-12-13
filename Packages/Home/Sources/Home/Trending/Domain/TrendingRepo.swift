/// ≈ `interface TrendingRepo`. Domain owns the interface; Data implements it (dependency points inward).
protocol TrendingRepo: Sendable {
    func refreshTrendingMovie() async -> AppResult<TrendingMoviesDomainModel>
    func observe() -> AsyncStream<Resource<TrendingMoviesDomainModel>>
    func getById(_ id: Int) async -> TrendingMovie?
}

/// ≈ `@Singleton class TrendingUseCase`. Thin on purpose: the view model talks to use cases, never repos.
struct TrendingUseCase: Sendable {
    let trendingRepo: any TrendingRepo

    func observe() -> AsyncStream<Resource<TrendingMoviesDomainModel>> { trendingRepo.observe() }
    func refresh() async -> AppResult<TrendingMoviesDomainModel> { await trendingRepo.refreshTrendingMovie() }
    func getById(_ id: Int) async -> TrendingMovie? { await trendingRepo.getById(id) }
}
