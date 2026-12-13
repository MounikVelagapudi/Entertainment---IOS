// JSON shapes from TMDB ≈ `TrendingMovieDTO.kt`, `PopularMovieDTO.kt`, `TopRatedDTO.kt`.
// Every field is optional, like Android's `= null` defaults: the mappers decide what to do with gaps.
// **`CodingKeys`** maps JSON snake_case names ≈ `@SerialName("poster_path")`.

/// One movie in a TMDB list. The three lists return the same fields, so one DTO serves all three
/// (Android has three nearly identical `ResultDTO` classes).
struct MovieResultDTO: Codable, Sendable, Equatable {
    var adult: Bool?
    var backdropPath: String?
    var genreIds: [Int?]?
    var id: Int?
    var mediaType: String?
    var originalLanguage: String?
    var originalTitle: String?
    var overview: String?
    var popularity: Double?
    var posterPath: String?
    var releaseDate: String?
    var title: String?
    var video: Bool?
    var voteAverage: Double?
    var voteCount: Int?

    enum CodingKeys: String, CodingKey {
        case adult, id, overview, popularity, title, video
        case backdropPath = "backdrop_path"
        case genreIds = "genre_ids"
        case mediaType = "media_type"
        case originalLanguage = "original_language"
        case originalTitle = "original_title"
        case posterPath = "poster_path"
        case releaseDate = "release_date"
        case voteAverage = "vote_average"
        case voteCount = "vote_count"
    }
}

/// A page of results ≈ `TrendingMovieDTO` / `PopularMovieDTO` / `TopRatedDTO`.
struct MovieListDTO: Codable, Sendable, Equatable {
    var page: Int?
    var results: [MovieResultDTO?]?
    var totalPages: Int?
    var totalResults: Int?

    enum CodingKeys: String, CodingKey {
        case page, results
        case totalPages = "total_pages"
        case totalResults = "total_results"
    }
}

/// Distinct names for each endpoint, matching Android. **`typealias`** = another name for a type.
typealias TrendingMovieDTO = MovieListDTO
typealias PopularMovieDTO = MovieListDTO
typealias TopRatedDTO = MovieListDTO
