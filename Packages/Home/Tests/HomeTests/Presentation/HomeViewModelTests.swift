// PRESENTATION › Home: `HomeViewModel` over the real repos + in-memory database ≈ Android's `HomeViewModelTest`.
// Covers: initial Loading, loadAll, 5-minute staleness, paging + in-flight guards, events, periodic sync, sync worker.

import Foundation
import Testing
@testable import Home

/// ≈ Android's `HomeViewModelTest`, plus paging and staleness.
@MainActor
@Suite struct HomeViewModelTests {
    let f: HomeFixture
    init() throws { f = try HomeFixture() }

    @Test func `onEvent OnTapOfDisclosure sets disclosures to the tapped media`() {
        let vm = f.viewModel()
        vm.onEvent(.onTapOfDisclosure(PreviewConstants.previewMovie))
        #expect(vm.disclosures == PreviewConstants.previewMovie)
    }

    @Test func `onEvent OnTapOfMovieCard does not change disclosures`() {
        let vm = f.viewModel()
        vm.onEvent(.onTapOfMovieCard(PreviewConstants.previewMovie))
        #expect(vm.disclosures == nil)
    }

    @Test func `onEvent OnTapOfRating emits a toast message with the tapped id`() throws {
        let vm = f.viewModel()
        vm.onEvent(.onTapOfRating(id: 8.2))
        let toast = try #require(vm.toast)
        #expect(toast.value == "Ratings tapped -- 8.2")
        vm.onEvent(.onToastShown(id: toast.id))            // the screen consumed it
        #expect(vm.toast == nil)
    }

    @Test func `dismissInfoSheet clears a previously set disclosure and is a no-op when already nil`() {
        let vm = f.viewModel()
        vm.onEvent(.onTapOfDisclosure(PreviewConstants.previewMovie))
        vm.dismissInfoSheet()
        #expect(vm.disclosures == nil)
        vm.dismissInfoSheet()
        #expect(vm.disclosures == nil)
    }

    @Test func `uiState starts as Loading for every section before loadAll is called`() {
        #expect(f.viewModel().uiState == HomeCombinedUiState())
    }

    @Test func `loadAll updates uiState to Success for every section when all use cases succeed`() async {
        let vm = f.viewModel()
        let observing = Task { await vm.observe() }
        defer { observing.cancel() }
        await vm.loadAll()
        await eventually {
            if case .success(let t) = vm.uiState.tmdbUiState, case .success(let p) = vm.uiState.popularMovieUiState,
               case .success(let r) = vm.uiState.topRatedMoviesUiState {
                return t.results.map(\.id) == [1, 2] && p.results.map(\.id) == [10, 11] && r.results.map(\.id) == [20, 21]
                    && p.results[0].mediaSource == .popular
            }
            return false
        }
    }

    @Test func `topRated stays on the cached Success state when a refresh fails (offline-first)`() async {
        let vm = f.viewModel()
        let observing = Task { await vm.observe() }
        defer { observing.cancel() }
        await vm.loadAll()
        f.api.topRated = { _ in throw URLError(.notConnectedToInternet) }
        await vm.loadAll()
        await eventually { if case .success = vm.uiState.topRatedMoviesUiState { true } else { false } }
    }

    @Test func `a section maps a Resource Error straight through`() async {
        f.api.trending = { throw URLError(.timedOut) }
        let vm = f.viewModel()
        let observing = Task { await vm.observe() }
        defer { observing.cancel() }
        await vm.loadAll()
        await eventually { vm.uiState.tmdbUiState == .error("TimeoutError") }
    }

    @Test func `scrolling to the end of popular loads the next page and appends it`() async {
        let vm = f.viewModel()
        await vm.loadAll()
        await vm.onEvent(.onScrolledToEnd(.popular))?.value
        #expect(vm.popularPage == 2)
        #expect(f.api.calls.filter { $0.hasPrefix("popular") } == ["popular1", "popular2"])
    }

    @Test func `a second scroll-to-end while one is in flight is ignored`() async {
        let vm = f.viewModel()
        await vm.loadAll()
        let first = vm.onEvent(.onScrolledToEnd(.topRated))
        #expect(vm.onEvent(.onScrolledToEnd(.topRated)) == nil)
        await first?.value
    }

    @Test func `paging stops at the last page`() async {
        let vm = f.viewModel()
        await vm.loadAll()                                   // top rated: page 1 of 2
        await vm.onEvent(.onScrolledToEnd(.topRated))?.value // page 2
        await vm.onEvent(.onScrolledToEnd(.topRated))?.value // nothing left
        #expect(f.api.calls.filter { $0.hasPrefix("topRated") } == ["topRated1", "topRated2"])
    }

    @Test func `a failed page fetch keeps the page number so the next scroll retries it`() async {
        let vm = f.viewModel()
        await vm.loadAll()
        f.api.popular = { _ in throw URLError(.notConnectedToInternet) }
        await vm.onEvent(.onScrolledToEnd(.popular))?.value
        #expect(vm.popularPage == 1)
    }

    @Test func `trending has no paging`() {
        #expect(f.viewModel().onEvent(.onScrolledToEnd(.trending)) == nil)
    }

    @Test func `screen entry loads once, then only again after 5 minutes`() async {
        var clock = Date(timeIntervalSince1970: 0)
        let vm = f.viewModel(now: { clock })
        await vm.onScreenEntered()?.value
        #expect(vm.onScreenEntered() == nil) // fresh
        clock.addTimeInterval(HomeViewModel.staleAfterSeconds + 1)
        await vm.onScreenEntered()?.value
        #expect(f.api.calls.filter { $0 == "trending" }.count == 2)
    }

    @Test func `the periodic sync refreshes page 1 of every list on each tick until cancelled`() async {
        let vm = f.viewModel()
        let ticks = StateStream(0)
        let task = Task {
            await vm.runPeriodicSync(every: .seconds(900)) { _ in
                ticks.update { $0 += 1 }
                if ticks.value > 2 { throw CancellationError() }
            }
        }
        await task.value
        #expect(f.api.calls.sorted() == ["popular1", "popular1", "topRated1", "topRated1", "trending", "trending"])
    }

    @Test func `the sync worker asks for a retry when any list fails`() async {
        f.api.popular = { _ in throw URLError(.notConnectedToInternet) }
        let worker = HomeSyncWorker(trendingUseCase: f.trending, popularMovieUseCase: f.popular, topRatedUseCase: f.topRated)
        #expect(await worker.doWork() == .retry)
    }
}

/// One-time events (toast + ViewModel-driven navigation) ≈ Android tests asserting on `UserMessage(id)` state,
/// or Turbine's `navEvents.test { assertEquals(ToDetail(1), awaitItem()) }` for the Channel style.
@MainActor
@Suite struct HomeOneTimeEventTests {
    let f: HomeFixture
    init() throws { f = try HomeFixture() }

    @Test func `the same toast twice is two different events, so the screen shows it again`() throws {
        let vm = f.viewModel()
        vm.onEvent(.onTapOfRating(id: 8.2))
        let first = try #require(vm.toast)
        vm.onEvent(.onTapOfRating(id: 8.2))
        let second = try #require(vm.toast)
        #expect(first.value == second.value)
        #expect(first != second)                           // different ids → `.task(id:)` restarts the timer
    }

    @Test func `consuming an old toast does not clear a newer one`() throws {
        let vm = f.viewModel()
        vm.onEvent(.onTapOfRating(id: 1))
        let old = try #require(vm.toast)
        vm.onEvent(.onTapOfRating(id: 2))                  // a new toast arrives before the old one finished
        vm.onEvent(.onToastShown(id: old.id))              // the OLD one's timer ends
        #expect(vm.toast?.value == "Ratings tapped -- 2.0") // the new one survives
    }

    @Test func `surprise me with nothing loaded shows a toast and does not navigate`() {
        let vm = f.viewModel()
        vm.onEvent(.onTapOfSurpriseMe)
        #expect(vm.navigation == nil)
        #expect(vm.toast?.value == "Nothing loaded yet. Try again in a moment.")
    }

    @Test func `surprise me picks a loaded movie and asks the screen to navigate once`() async throws {
        let vm = f.viewModel()                             // pick = first movie (trending id 1)
        let observing = Task { await vm.observe() }
        defer { observing.cancel() }
        await vm.loadAll()
        await eventually { if case .success = vm.uiState.tmdbUiState { true } else { false } }

        vm.onEvent(.onTapOfSurpriseMe)
        let event = try #require(vm.navigation)
        #expect(event.value == .detail(id: 1, source: .trending))

        vm.onEvent(.onNavigationHandled(id: event.id))     // the screen navigated
        #expect(vm.navigation == nil)                      // so coming back won't navigate again
    }

    @Test func `the picker sees movies from every loaded section`() async {
        nonisolated(unsafe) var seen: [Int] = []
        let vm = f.viewModel(pick: { seen = $0.map(\.id); return nil })
        let observing = Task { await vm.observe() }
        defer { observing.cancel() }
        await vm.loadAll()
        await eventually {
            if case .success = vm.uiState.popularMovieUiState, case .success = vm.uiState.topRatedMoviesUiState,
               case .success = vm.uiState.tmdbUiState { true } else { false }
        }
        vm.onEvent(.onTapOfSurpriseMe)
        #expect(Set(seen) == [1, 2, 10, 11, 20, 21])
    }
}
