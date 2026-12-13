import Foundation

/// Builds the Home tab's object graph ≈ Hilt modules (`NetworkModule`, the repo `@Binds`, `@Singleton` use cases).
/// Swift has no Hilt, so this is the one place that knows concrete types; everything else sees protocols.
@MainActor
public final class HomeContainer {

    /// The app-wide instance. The app sets it at start-up with the TMDB key ≈ Hilt's `SingletonComponent`.
    /// `@MainActor` (on the class) makes this mutable `static var` safe: only the main thread touches it.
    public static var shared = HomeContainer(tmdbAPIKey: "")

    let trendingUseCase: TrendingUseCase
    let popularMovieUseCase: PopularMovieUseCase
    let topRatedUseCase: TopRatedUseCase
    let getMovieReviewsUseCase: GetMovieReviewsUseCase
    let getAiTakeUseCase: GetAiTakeUseCase

    /// - Parameters:
    ///   - tmdbAPIKey: ≈ `BuildConfig.TMDB_API_KEY`. Empty = the screen shows "TMDB API key missing".
    ///   - inMemory: `true` for previews/tests ≈ an in-memory Room database.
    public init(tmdbAPIKey: String, inMemory: Bool = false) {
        let api = URLSessionHomeScreenAPI(apiKey: tmdbAPIKey)
        // ≈ `ReviewsModule` + `AiModule` (Android binds `AiTextGenerator` to the Firebase one; iOS to Apple's on-device model).
        getMovieReviewsUseCase = GetMovieReviewsUseCase(reviewsRepo: ReviewsRepoImpl(reviewsAPI: URLSessionReviewsAPI(client: api.client)))
        getAiTakeUseCase = GetAiTakeUseCase(generator: FoundationModelsTextGenerator())
        let health = StorageHealthMonitor()
        // If the database can't even open, start in RAM-only mode ≈ StorageHealthMonitor's fallback.
        let dao: any OfflineCacheDao
        if let container = try? HomeDatabase.make(inMemory: inMemory) {
            dao = MovieCacheDao(modelContainer: container)
        } else {
            health.reportFailure(CocoaError(.fileReadCorruptFile))
            dao = MovieCacheDao(modelContainer: try! HomeDatabase.make(inMemory: true))
        }
        trendingUseCase = TrendingUseCase(trendingRepo: TrendingRepoImpl(api: api, dao: dao, health: health))
        popularMovieUseCase = PopularMovieUseCase(popularMoviesRepo: PopularMoviesRepoImpl(api: api, dao: dao, health: health))
        topRatedUseCase = TopRatedUseCase(topRatedRepo: TopRatedRepoImpl(api: api, dao: dao, health: health))
    }

    // ≈ `hiltViewModel()`.
    func makeHomeViewModel() -> HomeViewModel {
        HomeViewModel(trendingUseCase: trendingUseCase, popularMovieUseCase: popularMovieUseCase, topRatedUseCase: topRatedUseCase)
    }

    func makeMovieReviewsViewModel() -> MovieReviewsViewModel {
        MovieReviewsViewModel(getMovieReviews: getMovieReviewsUseCase, getAiTake: getAiTakeUseCase)
    }

    func makeMediaDetailsViewModel() -> MediaDetailsViewModel {
        MediaDetailsViewModel(popularMovieUseCase: popularMovieUseCase, topRatedUseCase: topRatedUseCase, trendingUseCase: trendingUseCase)
    }
}
