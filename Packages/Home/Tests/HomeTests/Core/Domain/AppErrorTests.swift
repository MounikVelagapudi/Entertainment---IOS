// CORE › Domain: the error/result types every layer shares.
// ≈ Android's tests for `sealed interface AppError`, `Result<D, E>` and `Resource<T>`.
// The error descriptions match Kotlin's `toString()` on purpose, because the screens show them as-is (like Android).

import Foundation
import Testing
@testable import Home

@Suite struct AppErrorTests {
    @Test(arguments: [
        (AppError.network(.noInternetError), "NoInternetError"),
        (.network(.timeoutError), "TimeoutError"),
        (.network(.connectionError), "ConnectionError"),
        (.network(.emptyResponseError), "EmptyResponseError"),
        (.networkFailure(.ioFailure), "IOFailure"),
        (.networkFailure(.emptyResponseFailure), "EmptyResponseFailure"),
        (.networkFailure(.malformedJsonFailure), "MalformedJsonFailure"),
        (.networkFailure(.unknownFailure), "UnknownFailure"),
        (.networkFailure(.cancelled), "Cancelled"),
        (.api(.unAuthenticatedError(code: 401, serviceErrorCode: 7, message: "bad key")),
         "UnAuthenticatedError(code=401, serviceErrorCode=7, message=bad key)"),
        (.apiFailure(.notFoundFailure(code: 404, serviceErrorCode: 34, message: "x")), "NotFoundFailure(code=404, serviceErrorCode=34, message=x)"),
        (.apiFailure(.internalServerFailure(code: 500, serviceErrorCode: 0, message: "y")), "InternalServerFailure(code=500, serviceErrorCode=0, message=y)"),
        (.apiFailure(.serverFailure(code: 503, serviceErrorCode: 0, message: "z")), "ServerFailure(code=503, serviceErrorCode=0, message=z)"),
        (.data(.badDataError), "BadDataError"),
        (.ai(.serviceDisabled), "ServiceDisabled"),
        (.ai(.quotaExceeded), "QuotaExceeded"),
        (.ai(.blocked), "Blocked"),
    ])
    func `every error prints like its Kotlin toString`(error: AppError, text: String) {
        // **`"\(error)"`** uses `CustomStringConvertible.description` ≈ calling `toString()`.
        #expect("\(error)" == text)
    }

    @Test func `only the cancelled marker counts as a cancellation`() {
        #expect(AppError.networkFailure(.cancelled).isCancellation)
        #expect(!AppError.networkFailure(.unknownFailure).isCancellation)
        #expect(!AppError.network(.timeoutError).isCancellation)
    }
}

@Suite struct AppResultTests {
    @Test func `map transforms success and passes errors through untouched`() {
        // ≈ `Result.map { }`: only the success value changes.
        #expect(AppResult<Int>.success(2).map { $0 * 10 } == .success(20))
        #expect(AppResult<Int>.error(.network(.timeoutError)).map { $0 * 10 } == .error(.network(.timeoutError)))
        #expect(AppResult<Int>.failure(.data(.badDataError)).map { $0 * 10 } == .failure(.data(.badDataError)))
    }

    @Test func `a throwing transform becomes a malformed json failure`() {
        struct Boom: Error {}
        #expect(AppResult<Int>.success(1).map { _ -> Int in throw Boom() } == .failure(.networkFailure(.malformedJsonFailure)))
    }

    @Test func `appError reads the error of either error case and nil on success`() {
        #expect(AppResult<Int>.success(1).appError == nil)
        #expect(AppResult<Int>.error(.network(.noInternetError)).appError == .network(.noInternetError))
        #expect(AppResult<Int>.failure(.networkFailure(.ioFailure)).appError == .networkFailure(.ioFailure))
    }

    @Test func `Resource map only changes success`() {
        // ≈ mapping a `Resource<T>` inside a Flow: Loading and Error pass through.
        #expect(Resource<Int>.success(3).map { $0 + 1 } == .success(4))
        #expect(Resource<Int>.loading.map { $0 + 1 } == .loading)
        #expect(Resource<Int>.error("x").map { $0 + 1 } == .error("x"))
    }
}
