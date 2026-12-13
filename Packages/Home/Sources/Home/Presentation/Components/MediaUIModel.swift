import Foundation

// UI-only models: what the screens draw. ≈ Android's `core/presentation/reusable_components/MediaUIModel.kt`
// + `events/MediaUiEvents.kt` + `CoreConstants.kt`. Domain types never reach a View directly.

/// A row of cards ≈ `@Immutable data class MediaUIModel`.
struct MediaUIModel: Equatable, Sendable {
    let totalResults: Int
    let totalPages: Int
    let results: [MediaResults]
}

/// One card ≈ `@Immutable data class MediaResults`. **`Identifiable`** ≈ `key = { it.id }` in a LazyRow.
struct MediaResults: Equatable, Hashable, Sendable, Identifiable {
    let title: String
    let releaseDate: String
    let imageUrl: String
    let id: Int
    let ratings: Double
    var overview: String? = nil
    let mediaSource: MediaSource
}

/// Which list a card came from, so the detail screen knows which cache to read ≈ `enum class MediaSource`.
enum MediaSource: String, CaseIterable, Sendable, Hashable {
    case trending = "TRENDING"
    case popular = "POPULAR"
    case toprated = "TOPRATED"
}

/// ≈ `enum class Section`.
enum Section: Sendable {
    case trending, popular, topRated
}

/// Everything the user can do on a card ≈ `sealed interface MediaUiEvents` (one-way data flow: View → ViewModel).
enum MediaUiEvents: Equatable, Sendable {
    case onTapOfMovieCard(MediaResults)
    case onTapOfRating(id: Double)
    case onTapOfDisclosure(MediaResults)
    case onScrolledToEnd(Section)
    // iOS additions (not in Android's MediaUiEvents), for learning one-time events:
    /// Toolbar 🎲: the ViewModel picks a movie and ASKS the screen to navigate (ViewModel-driven navigation).
    case onTapOfSurpriseMe
    /// The screen showed the toast with this id → clear it ≈ `userMessageShown(id)`.
    case onToastShown(id: UUID)
    /// The screen performed the navigation with this id → clear it.
    case onNavigationHandled(id: UUID)
}

/// ≈ `object MediaUiFormatterUtils` + `TMDB_POSTER_BASE_URL`.
enum MediaUiFormatterUtils {
    static let tmdbPosterBaseURL = "https://image.tmdb.org/t/p/w342"

    /// `nil` for an empty path ≈ `path.takeIf { it.isNotEmpty() }?.let { "$BASE$it" }`.
    static func posterURL(_ path: String) -> URL? {
        path.isEmpty ? nil : URL(string: tmdbPosterBaseURL + path)
    }

    /// 7.456 → "7.5" ≈ `String.format(Locale.US, "%.1f", voteAverage)`.
    static func rating(_ voteAverage: Double) -> String {
        String(format: "%.1f", locale: Locale(identifier: "en_US"), voteAverage)
    }
}

/// "Trending this week" → "trending_this_week", for stable UI-test ids ≈ `fun sectionKey(title)`.
func sectionKey(_ title: String) -> String {
    let lowered = title.trimmingCharacters(in: .whitespaces).lowercased()
    let replaced = lowered.replacing(/[^a-z0-9]+/, with: "_") // **Regex literal** `/.../` ≈ `Regex("...")`
    return replaced.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
}
