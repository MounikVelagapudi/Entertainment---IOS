import Foundation

/// TMDB endpoints for the Home tab ≈ Android's Retrofit `interface HomeScreenApi`.
protocol HomeScreenAPI: Sendable {
    /// GET 3/trending/movie/week
    func getTrendingMovies() async throws -> APIResponse<TrendingMovieDTO>
    /// GET 3/movie/popular?language=en-US&page=N
    func getPopularMovies(page: Int) async throws -> APIResponse<PopularMovieDTO>
    /// GET 3/movie/top_rated?language=en-US&page=N
    func getTopRatedMovie(page: Int) async throws -> APIResponse<TopRatedDTO>
}

/// The real Home client ≈ what Retrofit generates from `HomeScreenApi`.
struct URLSessionHomeScreenAPI: HomeScreenAPI {
    let client: TMDBClient

    init(apiKey: String) { client = TMDBClient(apiKey: apiKey) }
    /// For tests: pass a client whose `URLSession` is stubbed ≈ building Retrofit with a test `OkHttpClient`.
    init(client: TMDBClient) { self.client = client }

    func getTrendingMovies() async throws -> APIResponse<TrendingMovieDTO> {
        try await client.get("3/trending/movie/week")
    }

    func getPopularMovies(page: Int) async throws -> APIResponse<PopularMovieDTO> {
        try await client.get("3/movie/popular", query: ["language": "en-US", "page": "\(page)"])
    }

    func getTopRatedMovie(page: Int) async throws -> APIResponse<TopRatedDTO> {
        try await client.get("3/movie/top_rated", query: ["language": "en-US", "page": "\(page)"])
    }
}

/// Shared TMDB plumbing ≈ the one `Retrofit` instance from Android's `NetworkModule` that every `*Api` is created from.
/// The API key goes in the `api_key` query parameter, like `@Query("api_key") = BuildConfig.TMDB_API_KEY`.
struct TMDBClient: Sendable {
    static let baseURL = URL(string: "https://api.themoviedb.org/")!

    let apiKey: String
    var baseURL: URL = Self.baseURL
    var session: URLSession = .shared

    func get<T: Decodable & Sendable>(_ path: String, query: [String: String] = [:]) async throws -> APIResponse<T> {
        // No key configured: answer like the server would (401), so the screen explains what to do.
        guard !apiKey.isEmpty else {
            let body = try JSONEncoder().encode(ErrorResponse(
                httpStatusCode: 401,
                message: "TMDB API key missing. Put it in Entertainment/Secrets.swift (see README).",
                serviceErrorCode: 401
            ))
            return APIResponse(code: 401, body: nil, errorBody: body)
        }
        let items = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
            + [URLQueryItem(name: "api_key", value: apiKey)]
        let url = baseURL.appending(path: path).appending(queryItems: items)
        let (data, response) = try await session.data(from: url)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(code) else { return APIResponse(code: code, body: nil, errorBody: data) }
        // A bad body throws `DecodingError` → MalformedJsonFailure in `SafeNetwork` (≈ SerializationException).
        return APIResponse(code: code, body: data.isEmpty ? nil : try JSONDecoder().decode(T.self, from: data), errorBody: nil)
    }
}
