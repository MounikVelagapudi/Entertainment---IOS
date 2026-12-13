/// ≈ `data class PopularMoviesDomainModel`.
struct PopularMoviesDomainModel: MediaListDomainModel, Equatable {
    let page: Int
    let results: [PopularMovie]
    let totalPages: Int
    let totalResults: Int
}

/// ≈ `data class PopularMovie(...) : MediaItem`, trimmed to what the app shows. Popular is the list whose
/// overview reaches the info sheet (like Android).
struct PopularMovie: MediaItem, Equatable {
    let id: Int
    let title: String
    let overview: String
    let posterPath: String
    let releaseDate: String
    let voteAverage: Double
}
