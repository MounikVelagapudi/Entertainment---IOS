// MOVIES › Data › Repository: the three offline-first repos over a REAL in-memory SwiftData database.
// ≈ Android's `TopRatedRepoImplTest` / `PopularMoviesRepoImplTest` with `Room.inMemoryDatabaseBuilder` and a fake API.
// Checks: cache writes, cache kept on failure, Loading/Success/Error from `observe()`, paging sortOrder, RAM fallback.

import Foundation
import Testing
@testable import Home

/// ≈ `TopRatedRepoImplTest` + `PopularMoviesRepoImplTest`, run against all three repos where it applies.
@Suite struct RepoTests {
    @Test func `refresh writes the mapped network response into the cache on success`() async throws {
        let f = try HomeFixture()
        #expect(await f.topRated.refresh(page: 1) == .success(TopRatedDataMapper().map(TestData.page([20, 21], totalPages: 2))))
        let cached = await firstMatch(f.topRated.observe()) { if case .success = $0 { true } else { false } }
        guard case .success(let model) = cached else { Issue.record("no success"); return }
        #expect(model.results.map(\.id) == [20, 21])
    }

    @Test func `refresh leaves the cache untouched when the network call fails`() async throws {
        let f = try HomeFixture()
        _ = await f.topRated.refresh(page: 1)
        f.api.topRated = { _ in throw URLError(.notConnectedToInternet) }
        #expect(await f.topRated.refresh(page: 1) == .error(.network(.noInternetError)))
        let state = await firstMatch(f.topRated.observe()) { _ in true }
        guard case .success(let model) = state else { Issue.record("cache lost"); return }
        #expect(model.results.count == 2) // offline-first: still showing cached data
    }

    @Test func `observe emits Loading when the cache is empty and there's no refresh error`() async throws {
        let f = try HomeFixture()
        #expect(await firstMatch(f.trending.observe()) { _ in true } == .loading)
    }

    @Test func `observe emits Error when the cache is empty and the last refresh failed`() async throws {
        let f = try HomeFixture()
        f.api.trending = { throw URLError(.notConnectedToInternet) }
        _ = await f.trending.refresh()
        #expect(await firstMatch(f.trending.observe()) { _ in true } == .error("NoInternetError"))
    }

    @Test func `second page's sortOrder continues from the cache's row count instead of restarting at 0`() async throws {
        let f = try HomeFixture()
        _ = await f.popular.refresh(page: 1)
        _ = await f.popular.refresh(page: 2)
        let records = try await f.dao.observeAllNow(.popular)
        #expect(records.map(\.id) == [10, 11, 12, 13])
        #expect(records.map(\.sortOrder) == [0, 1, 2, 3])
    }

    @Test func `the three lists are cached separately even for the same movie id`() async throws {
        let f = try HomeFixture()
        f.api.trending = { .ok(TestData.page([7])) }
        f.api.popular = { _ in .ok(TestData.page([7])) }
        _ = await f.trending.refresh()
        _ = await f.popular.refresh(page: 1)
        let (trending, popular, topRated) = (try await f.dao.count(.trending), try await f.dao.count(.popular), try await f.dao.count(.topRated))
        #expect(trending == 1 && popular == 1 && topRated == 0)
    }

    @Test func `a repeated refresh replaces rows instead of duplicating them`() async throws {
        let f = try HomeFixture()
        _ = await f.trending.refresh()
        _ = await f.trending.refresh()
        #expect(try await f.dao.count(.trending) == 2)
    }

    @Test func `refresh reports a storage write failure to the health monitor and falls back to the RAM buffer`() async throws {
        let f = try HomeFixture(dao: BrokenDao())
        _ = await f.topRated.refresh(page: 1)
        #expect(f.health.isCompromised)
        let state = await firstMatch(f.topRated.observe()) { if case .success = $0 { true } else { false } }
        guard case .success(let model) = state else { Issue.record("RAM buffer not served"); return }
        #expect(model.results.map(\.id) == [20, 21])
    }

    @Test func `getById reads from the cache when storage is healthy`() async throws {
        let f = try HomeFixture()
        _ = await f.popular.refresh(page: 1)
        #expect(await f.popular.getById(11)?.title == "Movie 11")
    }

    @Test func `getById returns nil when storage is healthy but has no matching row`() async throws {
        #expect(try await HomeFixture().trending.getById(999) == nil)
    }

    @Test func `getById falls back to the RAM buffer when storage throws`() async throws {
        let f = try HomeFixture(dao: BrokenDao())
        _ = await f.trending.refresh()
        #expect(await f.trending.getById(2)?.title == "Movie 2")
    }

    @Test func `a broken storage flags every repo sharing the monitor`() async throws {
        let f = try HomeFixture(dao: BrokenDao())
        _ = await f.trending.refresh()
        _ = await f.popular.refresh(page: 1) // never touches storage now: straight to RAM
        #expect(await f.popular.getById(10) != nil)
    }
}
