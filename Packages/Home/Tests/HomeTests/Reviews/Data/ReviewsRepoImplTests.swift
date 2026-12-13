// REVIEWS › Data › Repository: API + mapper + SafeNetwork error handling ≈ Android's `ReviewsRepoImplTest`.

import Foundation
import Testing
@testable import Home

@Suite struct ReviewsRepoImplTests {
    @Test func `success maps the body through the mapper and requests the given movie id`() async {
        let api = FakeReviewsAPI()
        api.respond = { _ in .ok(ReviewsDTO(results: [ReviewData.row("r1")])) }
        #expect(await ReviewsRepoImpl(reviewsAPI: api).getMovieReviews(movieId: 550).map(\.count) == .success(1))
        #expect(api.movieIds == [550])
    }

    @Test func `404 with TMDB's error body maps to NotFoundFailure carrying the HTTP code`() async {
        let api = FakeReviewsAPI()
        api.respond = { _ in APIResponse(code: 404, body: nil, errorBody: Data(#"{"status_code":34}"#.utf8)) }
        guard case .failure(.apiFailure(.notFoundFailure(let code, _, _))) = await ReviewsRepoImpl(reviewsAPI: api).getMovieReviews(movieId: 1) else {
            Issue.record("wrong case"); return
        }
        #expect(code == 404)
    }

    @Test func `unknown host is retried then maps to NoInternetError`() async {
        let api = FakeReviewsAPI()
        api.respond = { _ in throw URLError(.cannotFindHost) }
        #expect(await ReviewsRepoImpl(reviewsAPI: api).getMovieReviews(movieId: 1).appError == .network(.noInternetError))
        #expect(api.movieIds.count == 3) // 1 + 2 retries
    }

    @Test func `generic IO failure maps to IOFailure without retrying`() async {
        let api = FakeReviewsAPI()
        api.respond = { _ in throw URLError(.badServerResponse) }
        #expect(await ReviewsRepoImpl(reviewsAPI: api).getMovieReviews(movieId: 1).appError == .networkFailure(.ioFailure))
        #expect(api.movieIds.count == 1)
    }

    @Test func `the use case returns the repo's result as-is`() async {
        let api = FakeReviewsAPI()
        api.respond = { _ in throw URLError(.timedOut) }
        let useCase = GetMovieReviewsUseCase(reviewsRepo: ReviewsRepoImpl(reviewsAPI: api))
        #expect(await useCase(1).appError == .network(.timeoutError)) // `useCase(1)` uses callAsFunction
    }
}
