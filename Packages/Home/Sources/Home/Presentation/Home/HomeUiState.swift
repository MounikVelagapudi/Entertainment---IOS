/// One section's state ≈ `sealed interface MediaSectionUiState { Loading; Success(data); Error(message) }`.
enum MediaSectionUiState: Equatable, Sendable {
    case loading
    case success(MediaUIModel)
    case error(String)
}

/// The whole Home screen ≈ `data class HomeCombinedUiState`. (Android's never-used OMDb slot is left out.)
struct HomeCombinedUiState: Equatable, Sendable {
    var tmdbUiState: MediaSectionUiState = .loading        // "Trending this week"
    var popularMovieUiState: MediaSectionUiState = .loading
    var topRatedMoviesUiState: MediaSectionUiState = .loading
}

extension MediaListDomainModel {
    /// Domain → UI ≈ `fun MediaListDomainModel.toMediaUiModel(mediaSource)`.
    /// Like Android, only Popular passes its overview through (`(it as? PopularMovie)?.overview`).
    func toMediaUiModel(_ mediaSource: MediaSource) -> MediaUIModel {
        MediaUIModel(
            totalResults: totalResults,
            totalPages: totalPages,
            results: results.filter { $0.id != 0 }.map {
                MediaResults(
                    title: $0.title, releaseDate: $0.releaseDate, imageUrl: $0.posterPath, id: $0.id,
                    ratings: $0.voteAverage,
                    overview: ($0 as? PopularMovie)?.overview, // `as?` = safe cast ≈ Kotlin's `as?`
                    mediaSource: mediaSource
                )
            }
        )
    }
}

extension Resource where T: MediaListDomainModel {
    /// ≈ the `when (resource) { Loading -> ...; Success -> ...; Error -> ... }` in HomeViewModel.
    func toSectionState(_ source: MediaSource) -> MediaSectionUiState {
        switch self {
        case .loading: .loading
        case .success(let data): .success(data.toMediaUiModel(source))
        case .error(let message): .error(message)
        }
    }
}
