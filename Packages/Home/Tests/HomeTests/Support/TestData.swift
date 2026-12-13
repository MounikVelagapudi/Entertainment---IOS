// SUPPORT › Test data builders and fixtures ≈ Android test `object TestData { fun movie(...) }` + a `@Before` setup.
// `HomeFixture` wires the REAL repos over an in-memory database, like `Room.inMemoryDatabaseBuilder(...)`.

import Foundation
import Testing
@testable import Home

enum TestData {
    static func movie(_ id: Int?, title: String? = nil) -> MovieResultDTO {
        MovieResultDTO(adult: false, backdropPath: "/b\(id ?? 0).jpg", genreIds: [28, nil, 12], id: id, mediaType: "movie",
                       originalLanguage: "en", originalTitle: title ?? "Movie \(id ?? 0)", overview: "Overview \(id ?? 0)",
                       popularity: 10, posterPath: "/p\(id ?? 0).jpg", releaseDate: "2024-01-01", title: title ?? "Movie \(id ?? 0)",
                       video: false, voteAverage: 7.25, voteCount: 100)
    }

    static func page(_ ids: [Int?], page: Int = 1, totalPages: Int = 1) -> MovieListDTO {
        MovieListDTO(page: page, results: ids.map { movie($0) }, totalPages: totalPages, totalResults: ids.count)
    }
}

enum ReviewData {
    static func row(_ id: String?, author: String? = "Ann", username: String? = nil, rating: Double? = 7, content: String? = "Great film.",
                    created: String? = "2024-05-12T10:15:30.000Z") -> ReviewResultDTO {
        ReviewResultDTO(author: author, authorDetails: AuthorDetailsDTO(name: nil, username: username, avatarPath: nil, rating: rating),
                        content: content, createdAt: created, id: id, updatedAt: nil, url: nil)
    }

    static func review(_ id: String, rating: Double? = nil, content: String = "Good.", created: String = "2024-01-01") -> MovieReview {
        MovieReview(id: id, author: "a", rating: rating, content: content, createdAt: created)
    }
}

/// A fresh in-memory cache + all three repos, the way `HomeContainer` wires them.
struct HomeFixture {
    let api = FakeHomeScreenAPI()
    let health = StorageHealthMonitor()
    let dao: any OfflineCacheDao
    let trending: TrendingUseCase
    let popular: PopularMovieUseCase
    let topRated: TopRatedUseCase

    init(dao: (any OfflineCacheDao)? = nil) throws {
        self.dao = try dao ?? MovieCacheDao(modelContainer: HomeDatabase.make(inMemory: true))
        trending = TrendingUseCase(trendingRepo: TrendingRepoImpl(api: api, dao: self.dao, health: health))
        popular = PopularMovieUseCase(popularMoviesRepo: PopularMoviesRepoImpl(api: api, dao: self.dao, health: health))
        topRated = TopRatedUseCase(topRatedRepo: TopRatedRepoImpl(api: api, dao: self.dao, health: health))
    }

    @MainActor
    /// `pick` defaults to "the first movie" so "Surprise me" tests are deterministic (the app uses `randomElement()`).
    func viewModel(now: @escaping () -> Date = Date.init,
                   pick: @escaping ([MediaResults]) -> MediaResults? = { $0.first }) -> HomeViewModel {
        HomeViewModel(trendingUseCase: trending, popularMovieUseCase: popular, topRatedUseCase: topRated, now: now, pick: pick)
    }
}
