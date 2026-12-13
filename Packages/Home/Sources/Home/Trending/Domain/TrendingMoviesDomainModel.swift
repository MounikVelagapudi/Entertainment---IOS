// Domain = plain Swift only ≈ Android's `:feature:tabs:tmdb:trending` `domain` package.

/// ≈ `data class TrendingMoviesDomainModel(page, results, totalPages, totalResults) : MediaListDomainModel`.
struct TrendingMoviesDomainModel: MediaListDomainModel, Equatable {
    let page: Int
    let results: [TrendingMovie]
    let totalPages: Int
    let totalResults: Int
}

/// ≈ `data class TrendingMovie(...) : MediaItem`, trimmed to what the app shows (list card + detail screen).
/// TMDB sends ~15 fields; `TrendingDataMapper` drops the rest (`adult`, `genreIds`, `popularity`, …).
struct TrendingMovie: MediaItem, Equatable {
    let id: Int
    let title: String
    let overview: String
    let posterPath: String
    let releaseDate: String
    let voteAverage: Double
}
