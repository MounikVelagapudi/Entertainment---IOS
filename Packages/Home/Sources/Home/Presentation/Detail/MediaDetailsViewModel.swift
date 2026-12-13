import Observation

/// ≈ `sealed interface MediaDetailsUiState`.
enum MediaDetailsUiState: Equatable, Sendable {
    case loading
    case success(MediaResults)
    case error(String)
}

/// Looks a movie up in the offline cache by id (no network) ≈ Android's `MediaDetailsViewModel`.
@MainActor
@Observable
final class MediaDetailsViewModel {
    private(set) var detailsUiState: MediaDetailsUiState = .loading

    @ObservationIgnored private let popularMovieUseCase: PopularMovieUseCase
    @ObservationIgnored private let topRatedUseCase: TopRatedUseCase
    @ObservationIgnored private let trendingUseCase: TrendingUseCase

    init(popularMovieUseCase: PopularMovieUseCase, topRatedUseCase: TopRatedUseCase, trendingUseCase: TrendingUseCase) {
        self.popularMovieUseCase = popularMovieUseCase
        self.topRatedUseCase = topRatedUseCase
        self.trendingUseCase = trendingUseCase
    }

    /// ≈ `loadCachedData(id, source)`.
    func loadCachedData(id: Int, source: MediaSource?) async {
        detailsUiState = await findById(id, source).map { .success($0) } ?? .error("Failure")
    }

    /// `nil` source = a deep link that only knows the id -- try every cache ≈ `firstNotNullOfOrNull`.
    private func findById(_ id: Int, _ source: MediaSource?) async -> MediaResults? {
        switch source {
        case .popular: return await popularMovieUseCase.getById(id).map { $0.toMediaResults(.popular, overview: $0.overview) }
        case .toprated: return await topRatedUseCase.getById(id).map { $0.toMediaResults(.toprated) }
        case .trending: return await trendingUseCase.getById(id).map { $0.toMediaResults(.trending, overview: $0.overview) }
        case nil:
            for candidate in MediaSource.allCases {
                if let found = await findById(id, candidate) { return found }
            }
            return nil
        }
    }
}

extension MediaItem {
    /// ≈ `private fun MediaItem.toMediaResults(source, overview)`.
    func toMediaResults(_ source: MediaSource, overview: String? = nil) -> MediaResults {
        MediaResults(title: title, releaseDate: releaseDate, imageUrl: posterPath, id: id, ratings: voteAverage, overview: overview, mediaSource: source)
    }
}
