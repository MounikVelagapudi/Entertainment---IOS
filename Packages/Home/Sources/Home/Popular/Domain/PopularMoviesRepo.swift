/// ≈ `interface PopularMoviesRepo`.
protocol PopularMoviesRepo: Sendable {
    func observePopularMovies() -> AsyncStream<Resource<PopularMoviesDomainModel>>
    /// Syncs one page and returns it (with page/totalPages) so the caller can tell if there's more to load --
    /// the combined list itself only ever comes from `observePopularMovies()`.
    func refreshPopularMovies(page: Int) async -> AppResult<PopularMoviesDomainModel>
    func getById(_ id: Int) async -> PopularMovie?
}

/// ≈ `class PopularMovieUseCase`.
struct PopularMovieUseCase: Sendable {
    let popularMoviesRepo: any PopularMoviesRepo

    func observe() -> AsyncStream<Resource<PopularMoviesDomainModel>> { popularMoviesRepo.observePopularMovies() }
    func refresh(page: Int) async -> AppResult<PopularMoviesDomainModel> { await popularMoviesRepo.refreshPopularMovies(page: page) }
    /// Detail-screen lookup by id, independent of the network.
    func getById(_ id: Int) async -> PopularMovie? { await popularMoviesRepo.getById(id) }
}
