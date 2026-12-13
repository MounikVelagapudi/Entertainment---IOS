// SUPPORT › Test doubles: hand-written fakes that replace real dependencies.
// ≈ the fakes you'd put in Android's `src/test/.../fakes` (or MockK `every { } returns`), written by hand because
// Swift has no MockK. Each fake records what was called so tests can verify it ≈ `coVerify { api.getX() }`.
// `@unchecked Sendable`: we promise the compiler these are safe across threads (they're only touched by one test).

import Foundation
import Testing
@testable import Home

/// Scripted TMDB answers ≈ a MockWebServer / `coEvery { api.getX() } returns Response.success(dto)`.
final class FakeHomeScreenAPI: HomeScreenAPI, @unchecked Sendable {
    private let lock = NSLock()
    var trending: () throws -> APIResponse<TrendingMovieDTO> = { .ok(TestData.page([1, 2])) }
    var popular: (Int) throws -> APIResponse<PopularMovieDTO> = { page in .ok(TestData.page(page == 1 ? [10, 11] : [12, 13], page: page, totalPages: 3)) }
    var topRated: (Int) throws -> APIResponse<TopRatedDTO> = { page in .ok(TestData.page([20, 21], page: page, totalPages: 2)) }
    private(set) var calls: [String] = []

    private func record(_ call: String) { lock.withLock { calls.append(call) } }

    func getTrendingMovies() async throws -> APIResponse<TrendingMovieDTO> { record("trending"); return try trending() }
    func getPopularMovies(page: Int) async throws -> APIResponse<PopularMovieDTO> { record("popular\(page)"); return try popular(page) }
    func getTopRatedMovie(page: Int) async throws -> APIResponse<TopRatedDTO> { record("topRated\(page)"); return try topRated(page) }
}

extension APIResponse {
    static func ok(_ body: T) -> APIResponse<T> { APIResponse(code: 200, body: body, errorBody: nil) }
}

/// A DAO whose every call throws ≈ mocking Room to throw `SQLiteException`.
final class BrokenDao: OfflineCacheDao {
    struct DiskFull: Error {}
    let changes = StateStream(0)
    func observeAllNow(_ list: MovieList) async throws -> [MovieRecord] { throw DiskFull() }
    func findById(_ list: MovieList, id: Int) async throws -> MovieRecord? { throw DiskFull() }
    func count(_ list: MovieList) async throws -> Int { throw DiskFull() }
    func addDataToCache(_ list: MovieList, _ records: [MovieRecord]) async throws { throw DiskFull() }
}

/// Scripted reviews endpoint.
final class FakeReviewsAPI: ReviewsAPI, @unchecked Sendable {
    /// **`@Sendable`** closure: may run on any thread. Without it, a closure written in a `@MainActor` test is main-only and Swift traps when the repo calls it in the background.
    var respond: @Sendable (Int) throws -> APIResponse<ReviewsDTO> = { _ in .ok(ReviewsDTO(results: [])) }
    private(set) var movieIds: [Int] = []
    func getMovieReviews(movieId: Int, page: Int) async throws -> APIResponse<ReviewsDTO> {
        movieIds.append(movieId)
        return try respond(movieId)
    }
}

/// Emits scripted chunks, records the request ≈ `FakeAiTextGenerator`.
final class FakeAiTextGenerator: AiTextGenerator, @unchecked Sendable {
    var chunks: [AppResult<String>] = []
    var backend: AiBackend = .onDevice
    private(set) var requests: [AiRequest] = []
    func generate(_ request: AiRequest) -> AsyncStream<AppResult<String>> {
        requests.append(request)
        let chunks = self.chunks
        return AsyncStream { c in chunks.forEach { c.yield($0) }; c.finish() }
    }
}

/// Thread-safe counter for the closures above ≈ an `AtomicInteger`.
final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func increment() { lock.withLock { count += 1 } }
}
