// DATA › Repository: API + mapper + error handling (`SafeNetwork`) ≈ Android's `ReviewsRepoImpl`.

/// Reviews aren't cached (same as Android): always page 1 from the network ≈ `class ReviewsRepoImpl`.
struct ReviewsRepoImpl: ReviewsRepo {
    let reviewsAPI: any ReviewsAPI
    let mapper = ReviewsDataMapper()

    func getMovieReviews(movieId: Int) async -> AppResult<[MovieReview]> {
        await SafeNetwork.mappedAPICall(mapper: mapper) { [reviewsAPI] in try await reviewsAPI.getMovieReviews(movieId: movieId, page: 1) }
    }
}
