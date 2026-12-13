// PRESENTATION › Detail: `MediaDetailsViewModel` reading one movie from the cache ≈ Android's `MediaDetailsViewModelTest`.

import Foundation
import Testing
@testable import Home

/// ≈ tests for `MediaDetailsViewModel`.
@MainActor
@Suite struct MediaDetailsViewModelTests {
    @Test func `given a cached movie and its source then it shows that movie with the right overview`() async throws {
        let f = try HomeFixture()
        _ = await f.popular.refresh(page: 1)
        _ = await f.topRated.refresh(page: 1)
        let vm = MediaDetailsViewModel(popularMovieUseCase: f.popular, topRatedUseCase: f.topRated, trendingUseCase: f.trending)
        await vm.loadCachedData(id: 10, source: .popular)
        #expect(vm.detailsUiState == .success(MediaResults(title: "Movie 10", releaseDate: "2024-01-01", imageUrl: "/p10.jpg", id: 10, ratings: 7.25, overview: "Overview 10", mediaSource: .popular)))
        await vm.loadCachedData(id: 20, source: .toprated)
        guard case .success(let top) = vm.detailsUiState else { Issue.record("missing"); return }
        #expect(top.overview == nil && top.mediaSource == .toprated)
    }

    @Test func `given no source then every cache is tried`() async throws {
        let f = try HomeFixture()
        _ = await f.topRated.refresh(page: 1)
        let vm = MediaDetailsViewModel(popularMovieUseCase: f.popular, topRatedUseCase: f.topRated, trendingUseCase: f.trending)
        await vm.loadCachedData(id: 21, source: nil)
        guard case .success(let media) = vm.detailsUiState else { Issue.record("missing"); return }
        #expect(media.mediaSource == .toprated)
    }

    @Test func `given an unknown id then it is an error`() async throws {
        let f = try HomeFixture()
        let vm = MediaDetailsViewModel(popularMovieUseCase: f.popular, topRatedUseCase: f.topRated, trendingUseCase: f.trending)
        await vm.loadCachedData(id: 404, source: .trending)
        #expect(vm.detailsUiState == .error("Failure"))
    }
}
