// DI: `HomeContainer` wires the real object graph ≈ a Hilt test that checks the graph can be built
// (`@HiltAndroidTest` + `@Inject lateinit var`). These run fully offline: with an empty key the TMDB client
// answers 401 itself, so we can follow a real request through every layer without the internet.

import Foundation
import Testing
@testable import Home

@MainActor
@Suite struct HomeContainerTests {
    /// ≈ an in-memory Room database for the test component.
    let container = HomeContainer(tmdbAPIKey: "", inMemory: true)

    @Test func `the home view model starts with every section loading`() {
        let vm = container.makeHomeViewModel()
        #expect(vm.uiState.tmdbUiState == .loading && vm.uiState.popularMovieUiState == .loading && vm.uiState.topRatedMoviesUiState == .loading)
    }

    @Test func `with no key, a refresh travels through every real layer and lands as the 401 error`() async {
        // use case → repo → SafeNetwork → TMDBClient (401) → error mapping → cache.lastError
        let result = await container.trendingUseCase.refresh()
        guard case .error(.api(.unAuthenticatedError(let code, _, let message))) = result else {
            Issue.record("expected UnAuthenticatedError, got \(result)"); return
        }
        #expect(code == 401 && message.contains("Secrets.swift"))
    }

    @Test func `the reviews view model is wired to the real repo`() async {
        let vm = container.makeMovieReviewsViewModel()
        await vm.load(movieId: 550)?.value
        #expect(vm.uiState == .error("Couldn't load reviews (401)"))   // the real 401, turned into screen text
    }

    @Test func `the detail view model reads from the same cache the lists write to`() async {
        let vm = container.makeMediaDetailsViewModel()
        await vm.loadCachedData(id: 1, source: .popular)
        #expect(vm.detailsUiState == .error("Failure"))                      // empty cache → the "not found" state
    }
}
