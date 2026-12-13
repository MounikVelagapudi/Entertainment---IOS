// CORE › Data › Networking: cancellation must never look like an error.
// ≈ the Kotlin rule "always rethrow CancellationException". Swift has two cancel signals: `CancellationError`
// (Swift concurrency) and `URLError(.cancelled)` (URLSession); both must become `NetworkFailure.cancelled`.

import Foundation
import Testing
@testable import Home

@Suite struct CancellationTests {
    /// Both of Swift's "cancelled" signals. Parameterized ≈ `@ParameterizedTest`.
    static let cancellations: [any Error & Sendable] = [CancellationError(), URLError(.cancelled)]

    @Test(arguments: cancellations)
    func `safeCall turns either kind of cancellation into the cancelled marker and doesn't retry`(cancel: any Error & Sendable) async {
        let attempts = Counter()
        let result: AppResult<Int> = await SafeNetwork.safeCall(sleep: { _ in }) {
            attempts.increment()
            throw cancel
        }
        #expect(result == .failure(.networkFailure(.cancelled)))
        #expect(result.appError?.isCancellation == true)
        #expect(attempts.value == 1)   // a cancelled call is never retried
    }

    @Test func `URLError cancelled is not mistaken for an IO failure in the error table`() {
        let result: AppResult<Int> = SafeNetwork.mapErrorToResult(URLError(.cancelled))
        #expect(result == .failure(.networkFailure(.cancelled)))
    }

    @Test func `real failures are still real failures`() {
        #expect(AppError.network(.noInternetError).isCancellation == false)
        #expect(AppError.networkFailure(.ioFailure).isCancellation == false)
    }

    @Test(arguments: cancellations)
    func `a cancelled refresh leaves no error behind, so an empty section keeps Loading`(cancel: any Error & Sendable) async throws {
        let f = try HomeFixture()
        f.api.trending = { throw cancel }
        _ = await f.trending.refresh()
        // Compare with RepoTests' "observe emits Error … last refresh failed": with a real failure this would be .error.
        #expect(await firstMatch(f.trending.observe()) { _ in true } == .loading)
    }

    @Test func `a cancelled page fetch doesn't record an error for popular and top rated either`() async throws {
        let f = try HomeFixture()
        f.api.popular = { _ in throw URLError(.cancelled) }
        f.api.topRated = { _ in throw CancellationError() }
        _ = await f.popular.refresh(page: 1)
        _ = await f.topRated.refresh(page: 1)
        #expect(await firstMatch(f.popular.observe()) { _ in true } == .loading)
        #expect(await firstMatch(f.topRated.observe()) { _ in true } == .loading)
    }
}
