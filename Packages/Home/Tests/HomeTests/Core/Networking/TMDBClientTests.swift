// CORE › Data › Networking: the REAL HTTP clients (`TMDBClient`, `URLSessionHomeScreenAPI`, `URLSessionReviewsAPI`)
// talking to a stub server instead of TMDB ≈ Android's Retrofit tests with `MockWebServer`.
// They prove the requests are built right (path, query, api_key) and responses are parsed right (Codable).

import Foundation
import Testing
@testable import Home

@Suite struct TMDBClientTests {
    /// A real client whose network calls go to `respond` ≈ `Retrofit.Builder().baseUrl(server.url("/"))`.
    private func client(key: String = "test-key", _ respond: @escaping @Sendable (URLRequest) -> (Int, Data)) -> (TMDBClient, String) {
        let (session, id) = StubURLProtocol.session(respond)
        return (TMDBClient(apiKey: key, session: session), id)
    }

    /// A minimal TMDB list page as JSON (snake_case keys, like the real API).
    static let pageJSON = Data(#"{"page":2,"results":[{"id":7,"title":"Seven","poster_path":"/7.jpg","vote_average":8.1}],"total_pages":9,"total_results":180}"#.utf8)

    @Test func `trending calls GET 3 trending movie week with the api key`() async throws {
        let (client, id) = client { _ in (200, Self.pageJSON) }
        let response = try await URLSessionHomeScreenAPI(client: client).getTrendingMovies()

        let url = try #require(StubURLProtocol.requests(id).first?.url)   // **`#require`** ≈ `checkNotNull`: stop if nil
        #expect(url.path() == "/3/trending/movie/week")
        #expect(url.query()?.contains("api_key=test-key") == true)       // ≈ `@Query("api_key")`
        #expect(response.code == 200)
        #expect(response.body?.results?.first??.id == 7)                  // JSON → DTO by `Codable`
    }

    /// **`@Test(arguments:)`** ≈ `@ParameterizedTest`: one run per endpoint.
    @Test(arguments: ["popular", "top_rated"])
    func `paged lists send language and page as query parameters`(list: String) async throws {
        let (client, id) = client { _ in (200, Self.pageJSON) }
        let api = URLSessionHomeScreenAPI(client: client)
        let page = list == "popular" ? try await api.getPopularMovies(page: 2).body : try await api.getTopRatedMovie(page: 2).body

        let url = try #require(StubURLProtocol.requests(id).first?.url)
        #expect(url.path() == "/3/movie/\(list)")
        let query = url.query() ?? ""
        #expect(query.contains("language=en-US") && query.contains("page=2") && query.contains("api_key=test-key"))
        #expect(page?.page == 2 && page?.totalPages == 9)                // snake_case "total_pages" → totalPages
    }

    @Test func `reviews call GET 3 movie id reviews`() async throws {
        let (client, id) = client { _ in (200, Data(#"{"id":550,"results":[{"id":"r1","author":"Ann","content":"Good"}]}"#.utf8)) }
        let response = try await URLSessionReviewsAPI(client: client).getMovieReviews(movieId: 550, page: 1)

        #expect(StubURLProtocol.requests(id).first?.url?.path() == "/3/movie/550/reviews")   // ≈ `@Path("movie_id")`
        #expect(response.body?.results?.first??.author == "Ann")
    }

    @Test func `a non 2xx answer keeps the raw error body for SafeNetwork to parse`() async throws {
        let body = Data(#"{"status_code":7,"status_message":"Invalid API key"}"#.utf8)
        let (client, _) = client { _ in (401, body) }
        let response = try await URLSessionHomeScreenAPI(client: client).getTrendingMovies()

        #expect(response.code == 401 && response.body == nil)
        #expect(response.errorBody == body)                                // ≈ `response.errorBody()`
    }

    @Test func `a body that isn't the expected JSON throws DecodingError`() async {
        let (client, _) = client { _ in (200, Data("<html>oops</html>".utf8)) }
        // **`#expect(throws:)`** ≈ `assertThrows<SerializationException> { }`.
        await #expect(throws: DecodingError.self) { try await URLSessionHomeScreenAPI(client: client).getTrendingMovies() }
    }

    @Test func `with no key nothing is sent and a 401 with a how-to message comes back`() async throws {
        let (client, id) = client(key: "") { _ in (200, Self.pageJSON) }
        let response = try await URLSessionHomeScreenAPI(client: client).getTrendingMovies()

        #expect(StubURLProtocol.requests(id).isEmpty)                      // no network call at all
        #expect(response.code == 401)
        let message = try JSONDecoder().decode(ErrorResponse.self, from: try #require(response.errorBody)).message
        #expect(message.contains("Secrets.swift"))
    }

    @Test func `the full path from HTTP to a Result maps a 404 to NotFoundFailure`() async {
        let (client, _) = client { _ in (404, Data(#"{"httpStatusCode":404,"message":"nope","serviceErrorCode":34}"#.utf8)) }
        let api = URLSessionHomeScreenAPI(client: client)
        let result = await SafeNetwork.mappedAPICall(mapper: TrendingDataMapper()) { try await api.getTrendingMovies() }
        #expect(result.appError == .apiFailure(.notFoundFailure(code: 404, serviceErrorCode: 34, message: "nope")))
    }
}
