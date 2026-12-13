import Foundation
import Observation

/// The Home tab's view model (the "VM" in MVVM) ≈ Android's `@HiltViewModel class HomeViewModel : MediaEvents`.
///
/// MVVM on iOS works the same way as on Android:
/// - the **View** (`HomeScreenContent`) draws `uiState` and sends `MediaUiEvents` here,
/// - the **ViewModel** turns events into use-case calls and use-case results into UI state,
/// - it never imports SwiftUI or knows about views (≈ a ViewModel never holding a `Context`).
///
/// **`@Observable`** ≈ exposing `StateFlow`s: SwiftUI redraws exactly the views that read a changed property.
@MainActor
@Observable
final class HomeViewModel {

    /// ≈ `val uiState: StateFlow<HomeCombinedUiState>`.
    private(set) var uiState = HomeCombinedUiState()
    /// The card whose info sheet is open ≈ `val disclosures: StateFlow<MediaResults?>`.
    private(set) var disclosures: MediaResults?
    /// One-time toast ≈ Android's `val toastMessage: SharedFlow<String>`, but kept as STATE so it can't be lost
    /// (see `OneTimeEvent`). The view shows it, then sends `.onToastShown(id:)`.
    private(set) var toast: OneTimeEvent<String>?
    /// One-time navigation decided BY THE VIEWMODEL (not a plain tap). The view navigates, then sends
    /// `.onNavigationHandled(id:)`. The ViewModel says WHERE (`HomeDestination`), the view knows HOW (the nav stack).
    private(set) var navigation: OneTimeEvent<HomeDestination>?

    /// TMDB lists don't move minute to minute -- this bounds how often a tab flick re-fetches.
    static let staleAfterSeconds: TimeInterval = 5 * 60

    @ObservationIgnored private let trendingUseCase: TrendingUseCase
    @ObservationIgnored private let popularMovieUseCase: PopularMovieUseCase
    @ObservationIgnored private let topRatedUseCase: TopRatedUseCase
    @ObservationIgnored private let now: () -> Date
    /// Chooses the "Surprise me" movie. Injected so tests aren't random ≈ injecting a `Random` in Kotlin.
    @ObservationIgnored private let pick: ([MediaResults]) -> MediaResults?

    // Paging bookkeeping ≈ the private vars in HomeViewModel.kt. Left unchanged on a failed fetch so the next
    // scroll-to-end retries the same page instead of skipping it.
    @ObservationIgnored private(set) var popularPage = 1
    @ObservationIgnored private(set) var popularTotalPages = Int.max
    @ObservationIgnored private(set) var topRatedPage = 1
    @ObservationIgnored private(set) var topRatedTotalPages = Int.max
    /// Guards against firing another page load while one is in flight.
    @ObservationIgnored private var isPopularRefreshInFlight = false
    @ObservationIgnored private var isTopRatedRefreshInFlight = false
    /// `nil` = never loaded, which `shouldRefresh()` treats as stale.
    @ObservationIgnored private var lastLoadedAt: Date?
    /// ≈ `private var loadJob: Job?`: cancelled before a new load starts.
    @ObservationIgnored private var loadJob: Task<Void, Never>?

    init(trendingUseCase: TrendingUseCase, popularMovieUseCase: PopularMovieUseCase, topRatedUseCase: TopRatedUseCase,
         now: @escaping () -> Date = Date.init,
         pick: @escaping ([MediaResults]) -> MediaResults? = { $0.randomElement() }) {
        self.pick = pick
        self.trendingUseCase = trendingUseCase
        self.popularMovieUseCase = popularMovieUseCase
        self.topRatedUseCase = topRatedUseCase
        self.now = now
    }

    /// Follows the three cached lists while the screen is visible ≈ the three `observe().map { }.stateIn(...)`.
    /// Started from the view's `.task { }` (cancelled when the view goes away ≈ `WhileSubscribed`).
    func observe() async {
        let trending = trendingUseCase.observe()
        let popular = popularMovieUseCase.observe()
        let topRated = topRatedUseCase.observe()
        await withTaskGroup(of: Void.self) { group in
            group.addTask { for await r in trending { await self.set(\.tmdbUiState, r.toSectionState(.trending)) } }
            group.addTask { for await r in popular { await self.set(\.popularMovieUiState, r.toSectionState(.popular)) } }
            group.addTask { for await r in topRated { await self.set(\.topRatedMoviesUiState, r.toSectionState(.toprated)) } }
        }
    }

    /// **`WritableKeyPath`** = a reference to a property ≈ passing `HomeCombinedUiState::tmdbUiState`.
    private func set(_ keyPath: WritableKeyPath<HomeCombinedUiState, MediaSectionUiState>, _ value: MediaSectionUiState) {
        uiState[keyPath: keyPath] = value
    }

    // MARK: - Loading

    /// Called on every screen entry (first show, tab return, app back to foreground) ≈ `onScreenEntered()` from
    /// `repeatOnLifecycle(STARTED)`. Only reloads when the data is stale.
    @discardableResult
    func onScreenEntered() -> Task<Void, Never>? {
        loadJob?.cancel()
        guard shouldRefresh() else { return nil }
        let job = Task { await loadAll() }
        loadJob = job
        return job
    }

    /// All three sections in parallel; one failing doesn't stop the others ≈ `supervisorScope { async {}; ... }`.
    /// **`async let`** starts a child task right away ≈ `val x = async { }`, and `await` reads it ≈ `x.await()`.
    func loadAll() async {
        async let trending: Void = refreshTrendingData()
        async let popular: Void = refreshPopularData(page: popularPage)
        async let topRated: Void = refreshTopRatedData(page: topRatedPage)
        _ = await (trending, popular, topRated)
        if !Task.isCancelled { lastLoadedAt = now() }
    }

    private func shouldRefresh() -> Bool {
        guard let lastLoadedAt else { return true }
        return now().timeIntervalSince(lastLoadedAt) > Self.staleAfterSeconds
    }

    func fetchNextPopularPage() async {
        guard popularPage < popularTotalPages else { return }
        await refreshPopularData(page: popularPage + 1)
    }

    func fetchNextTopRatedPage() async {
        guard topRatedPage < topRatedTotalPages else { return }
        await refreshTopRatedData(page: topRatedPage + 1)
    }

    private func refreshTrendingData() async {
        _ = await trendingUseCase.refresh()
    }

    private func refreshPopularData(page: Int) async {
        if case .success(let data) = await popularMovieUseCase.refresh(page: page) {
            popularPage = page
            popularTotalPages = data.totalPages
        }
    }

    private func refreshTopRatedData(page: Int) async {
        if case .success(let data) = await topRatedUseCase.refresh(page: page) {
            topRatedPage = page
            topRatedTotalPages = data.totalPages
        }
    }

    // MARK: - Events (≈ `override fun onEvent(event: MediaUiEvents)`)

    @discardableResult
    func onEvent(_ event: MediaUiEvents) -> Task<Void, Never>? {
        switch event {
        case .onTapOfMovieCard:
            return nil // handled by the screen (navigates to the detail screen)
        case .onTapOfRating(let id):
            toast = OneTimeEvent("Ratings tapped -- \(id)")   // a NEW id every tap, even for the same text
            return nil
        case .onTapOfSurpriseMe:
            surpriseMe()
            return nil
        case .onToastShown(let id):
            // Only clear the toast that was shown. If a newer one arrived meanwhile, keep it.
            if toast?.id == id { toast = nil }
            return nil
        case .onNavigationHandled(let id):
            if navigation?.id == id { navigation = nil }
            return nil
        case .onTapOfDisclosure(let media):
            disclosures = media
            return nil
        case .onScrolledToEnd(let section):
            switch section {
            case .trending:
                return nil // the trending endpoint has no `page` param yet
            case .popular:
                guard !isPopularRefreshInFlight else { return nil }
                isPopularRefreshInFlight = true
                return Task {
                    defer { isPopularRefreshInFlight = false } // ≈ finally { setInFlight(false) }
                    await fetchNextPopularPage()
                }
            case .topRated:
                guard !isTopRatedRefreshInFlight else { return nil }
                isTopRatedRefreshInFlight = true
                return Task {
                    defer { isTopRatedRefreshInFlight = false }
                    await fetchNextTopRatedPage()
                }
            }
        }
    }

    func dismissInfoSheet() { disclosures = nil }

    /// Picks one movie from the loaded sections. This is real logic, which is why it lives HERE and not in the view:
    /// the ViewModel decides where to go, then emits a navigation event. Nothing loaded → a toast instead.
    private func surpriseMe() {
        let loaded = [uiState.tmdbUiState, uiState.popularMovieUiState, uiState.topRatedMoviesUiState]
            .flatMap { section -> [MediaResults] in            // **`flatMap`** ≈ Kotlin's `flatMap`
                if case .success(let model) = section { model.results } else { [] }
            }
        if let movie = pick(loaded) {
            navigation = OneTimeEvent(.detail(id: movie.id, source: movie.mediaSource))
        } else {
            toast = OneTimeEvent("Nothing loaded yet. Try again in a moment.")
        }
    }

    // MARK: - Periodic sync

    /// Re-syncs page 1 of every list every 15 minutes while the Home tab is visible ≈ `startHomeSync()` /
    /// `cancelHomeSync()` scheduling `HomeSyncWorker` from a `DisposableEffect`. Run from `.task { }`, so leaving the
    /// tab cancels it (≈ `onDispose { cancelHomeSync() }`). See README for why this isn't a background task on iOS.
    func runPeriodicSync(every interval: Duration = .seconds(15 * 60), sleep: (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) async {
        let worker = HomeSyncWorker(trendingUseCase: trendingUseCase, popularMovieUseCase: popularMovieUseCase, topRatedUseCase: topRatedUseCase)
        while !Task.isCancelled {
            do { try await sleep(interval) } catch { return }
            _ = await worker.doWork()
        }
    }
}

/// Keeps the cache warm ≈ Android's `HomeSyncWorker` (a periodic WorkManager `CoroutineWorker`).
struct HomeSyncWorker: Sendable {
    enum Result: Equatable { case success, retry }

    let trendingUseCase: TrendingUseCase
    let popularMovieUseCase: PopularMovieUseCase
    let topRatedUseCase: TopRatedUseCase

    /// Same shape as `loadAll()` -- one section failing shouldn't stop the others.
    func doWork() async -> Result {
        async let trending = trendingUseCase.refresh()
        async let popular = popularMovieUseCase.refresh(page: 1)
        async let topRated = topRatedUseCase.refresh(page: 1)
        let failed = await [trending.appError, popular.appError, topRated.appError].contains { $0 != nil }
        return failed ? .retry : .success
    }
}

/// Where the ViewModel can ask to go. It's NOT the view's `HomeScreen.Route`: the ViewModel must not depend on view
/// types ≈ a ViewModel emitting `NavigationEvent.ToDetail(id)` instead of calling `navController` itself.
enum HomeDestination: Equatable, Sendable {
    case detail(id: Int, source: MediaSource)
}
