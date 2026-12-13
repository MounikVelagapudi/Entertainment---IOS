// Reviews domain ≈ Android's `:feature:tabs:tmdb:reviews` `domain` package. Plain Swift only.

/// ≈ `data class MovieReview`.
struct MovieReview: Equatable, Sendable, Identifiable {
    let id: String
    let author: String
    let rating: Double?
    let content: String
    let createdAt: String
}

/// ≈ `interface ReviewsRepo`.
protocol ReviewsRepo: Sendable {
    func getMovieReviews(movieId: Int) async -> AppResult<[MovieReview]>
}

/// ≈ `class GetMovieReviewsUseCase { suspend operator fun invoke(movieId) }`.
/// **`callAsFunction`** lets you call the object like a function: `getMovieReviews(42)` ≈ Kotlin's `operator fun invoke`.
struct GetMovieReviewsUseCase: Sendable {
    let reviewsRepo: any ReviewsRepo

    func callAsFunction(_ movieId: Int) async -> AppResult<[MovieReview]> {
        await reviewsRepo.getMovieReviews(movieId: movieId)
    }
}
