// DATA › Remote: the HTTP endpoint for reviews ≈ Android's Retrofit `interface ReviewsApi`.
// Goes through the shared `TMDBClient` (≈ the one Retrofit instance), which adds the API key.

/// ≈ Android's Retrofit `interface ReviewsApi`.
protocol ReviewsAPI: Sendable {
    /// GET 3/movie/{movie_id}/reviews?language=en-US&page=1
    func getMovieReviews(movieId: Int, page: Int) async throws -> APIResponse<ReviewsDTO>
}

struct URLSessionReviewsAPI: ReviewsAPI {
    let client: TMDBClient

    func getMovieReviews(movieId: Int, page: Int = 1) async throws -> APIResponse<ReviewsDTO> {
        try await client.get("3/movie/\(movieId)/reviews", query: ["language": "en-US", "page": "\(page)"]) // ≈ @Path("movie_id")
    }
}
