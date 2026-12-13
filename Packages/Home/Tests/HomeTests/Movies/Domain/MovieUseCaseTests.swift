// MOVIES › Domain › Use cases: thin pass-throughs to the repo protocol, tested with a stub repo.
// ≈ Android's `TrendingUseCaseTest` / `TopRatedUseCaseTest` (`coEvery { repo.refresh() } returns ...`).

import Foundation
import Testing
@testable import Home

/// ≈ `TrendingUseCaseTest` + `TopRatedUseCaseTest`: use cases pass repo results through unchanged.
@Suite struct UseCaseTests {
    struct StubTopRatedRepo: TopRatedRepo {
        let result: AppResult<TopRatedDomainModel>
        let movie: TopRatedMovie?
        func observeTopRated() -> AsyncStream<Resource<TopRatedDomainModel>> { AsyncStream { $0.yield(.error("boom")); $0.finish() } }
        func refreshTopRatedAPI(page: Int) async -> AppResult<TopRatedDomainModel> { result }
        func getById(_ id: Int) async -> TopRatedMovie? { movie }
    }

    let model = TopRatedDataMapper().map(TestData.page([1]))

    @Test func `observe emits whatever the repo's unified Resource flow emits`() async {
        let useCase = TopRatedUseCase(topRatedRepo: StubTopRatedRepo(result: .success(model), movie: nil))
        #expect(await firstMatch(useCase.observe()) { _ in true } == .error("boom"))
    }

    @Test(arguments: [AppResult<TopRatedDomainModel>.error(.network(.timeoutError)), .failure(.networkFailure(.ioFailure))])
    func `refresh surfaces the repo's result as-is`(result: AppResult<TopRatedDomainModel>) async {
        #expect(await TopRatedUseCase(topRatedRepo: StubTopRatedRepo(result: result, movie: nil)).refresh(page: 1) == result)
    }

    @Test func `getById surfaces whatever the repo returns, including nil`() async {
        #expect(await TopRatedUseCase(topRatedRepo: StubTopRatedRepo(result: .success(model), movie: model.results[0])).getById(1) == model.results[0])
        #expect(await TopRatedUseCase(topRatedRepo: StubTopRatedRepo(result: .success(model), movie: nil)).getById(1) == nil)
    }

    @Test func `trending refresh calls the api exactly once and returns its mapped data`() async throws {
        let f = try HomeFixture()
        #expect(await f.trending.refresh() == .success(TrendingDataMapper().map(TestData.page([1, 2]))))
        #expect(f.api.calls == ["trending"])
    }
}
