/// ≈ `data class TopRatedDomainModel`.
struct TopRatedDomainModel: MediaListDomainModel, Equatable {
    let page: Int
    let results: [TopRatedMovie]
    let totalPages: Int
    let totalResults: Int
}

/// ≈ `data class TopRatedMovie(...) : MediaItem`, trimmed to what the app shows. No `overview`, same as Android
/// (so its info sheet says "No description available.").
struct TopRatedMovie: MediaItem, Equatable {
    let id: Int
    let title: String
    let posterPath: String
    let releaseDate: String
    let voteAverage: Double
}

/// ≈ `interface TopRatedRepo`.
protocol TopRatedRepo: Sendable {
    func observeTopRated() -> AsyncStream<Resource<TopRatedDomainModel>>
    func refreshTopRatedAPI(page: Int) async -> AppResult<TopRatedDomainModel>
    func getById(_ id: Int) async -> TopRatedMovie?
}

/// ≈ `class TopRatedUseCase`.
struct TopRatedUseCase: Sendable {
    let topRatedRepo: any TopRatedRepo

    /// Always-on read from the offline cache -- Loading/Success/Error is already folded in by the repo.
    func observe() -> AsyncStream<Resource<TopRatedDomainModel>> { topRatedRepo.observeTopRated() }
    /// Syncs the given page over the network; the returned page/totalPages tells the caller if there's more.
    func refresh(page: Int) async -> AppResult<TopRatedDomainModel> { await topRatedRepo.refreshTopRatedAPI(page: page) }
    func getById(_ id: Int) async -> TopRatedMovie? { await topRatedRepo.getById(id) }
}
