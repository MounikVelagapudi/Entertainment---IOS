import Foundation

/// An HTTP answer before it's turned into an `AppResult` ≈ Retrofit's `Response<T>`
/// (`code()`, `body()`, `errorBody()`).
struct APIResponse<T: Sendable>: Sendable {
    let code: Int
    let body: T?
    let errorBody: Data?
}

/// Error JSON shape the app expects ≈ `data class ErrorResponse(httpStatusCode, message, serviceErrorCode)`.
/// All three are required, like Android -- TMDB's own error JSON doesn't match, so it falls back (see below).
struct ErrorResponse: Codable, Equatable, Sendable {
    let httpStatusCode: Int
    let message: String
    let serviceErrorCode: Int
}

enum SafeNetwork {
    /// Retries for blips like a dropped Wi-Fi ≈ `TRANSIENT_RETRY_ATTEMPTS = 2`, `TRANSIENT_RETRY_DELAY_MS = 400`.
    static let transientRetryAttempts = 2
    static let transientRetryDelay: Duration = .milliseconds(400)

    /// Runs a call, retries transient failures, and turns everything into an `AppResult` ≈ `safeCall { }`.
    /// Cancellation comes back as `.failure(.networkFailure(.cancelled))` (see `isCancellation(_:)`), which callers ignore.
    /// That is our version of Kotlin rethrowing `CancellationException`.
    static func safeCall<T: Sendable>(
        sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        _ execute: @Sendable () async throws -> APIResponse<T>
    ) async -> AppResult<T> {
        var lastError: Error?
        for attempt in 0...transientRetryAttempts {
            do {
                return responseToResult(try await execute())
            } catch where isCancellation(error) {
                // Cancelled: don't retry, don't map to a real error. Before this fix, Swift's `CancellationError`
                // became "UnknownFailure" and URLSession's `URLError(.cancelled)` became "IOFailure", and the repos
                // stored that as the section's error.
                return .failure(.networkFailure(.cancelled))
            } catch {
                lastError = error
                guard isTransient(error) else { break }
                if attempt < transientRetryAttempts { try? await sleep(transientRetryDelay) }
            }
        }
        return mapErrorToResult(lastError!)
    }

    /// Swift has TWO ways of saying "cancelled", and both must be treated the same:
    /// • **`CancellationError`**: thrown by Swift concurrency (e.g. `Task.sleep`, `try Task.checkCancellation()`)
    ///   when the surrounding `Task` is cancelled ≈ Kotlin's `CancellationException`.
    /// • **`URLError(.cancelled)`**: thrown by `URLSession` when its request is cancelled. When a `Task` running
    ///   `session.data(from:)` is cancelled, URLSession cancels the request and throws THIS one, not `CancellationError`.
    ///   It looks like a network error, which is why it slipped through before.
    static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let urlError = error as? URLError, urlError.code == .cancelled { return true }
        return false
    }

    /// ≈ `Throwable.isTransientNetworkFailure()` (UnknownHost, Connect, SocketTimeout).
    static func isTransient(_ error: Error) -> Bool {
        guard let urlError = error as? URLError else { return false }
        return [.cannotFindHost, .dnsLookupFailed, .cannotConnectToHost, .timedOut].contains(urlError.code)
    }

    /// The single place errors become results ≈ `mapExceptionToResult(throwable)`.
    /// `URLError` codes play the role of Java's exception classes.
    static func mapErrorToResult<T>(_ error: Error) -> AppResult<T> {
        if isCancellation(error) { return .failure(.networkFailure(.cancelled)) }
        if error is DecodingError { return .failure(.networkFailure(.malformedJsonFailure)) } // ≈ SerializationException
        guard let urlError = error as? URLError else { return .failure(.networkFailure(.unknownFailure)) }
        switch urlError.code {
        case .notConnectedToInternet, .cannotFindHost, .dnsLookupFailed:           // ≈ UnknownHostException
            return .error(.network(.noInternetError))
        case .secureConnectionFailed, .cannotConnectToHost, .networkConnectionLost: // ≈ SSLHandshake / ConnectException
            return .error(.network(.connectionError))
        case .timedOut:                                                             // ≈ SocketTimeoutException
            return .error(.network(.timeoutError))
        default:                                                                    // ≈ other IOException
            return .failure(.networkFailure(.ioFailure))
        }
    }

    /// HTTP status → `AppResult` ≈ `responseToResult(response)`.
    static func responseToResult<T>(_ response: APIResponse<T>) -> AppResult<T> {
        if (200...299).contains(response.code) {
            guard let body = response.body else { return .error(.network(.emptyResponseError)) }
            return .success(body)
        }
        guard let server = parseErrorResponse(response) else { return .failure(.networkFailure(.emptyResponseFailure)) }
        let (code, service, message) = (server.httpStatusCode, server.serviceErrorCode, server.message)
        switch response.code {
        case 401, 403: return .error(.api(.unAuthenticatedError(code: code, serviceErrorCode: service, message: message)))
        case 404: return .failure(.apiFailure(.notFoundFailure(code: code, serviceErrorCode: service, message: message)))
        case 500: return .failure(.apiFailure(.internalServerFailure(code: code, serviceErrorCode: service, message: message)))
        default: return .failure(.apiFailure(.serverFailure(code: code, serviceErrorCode: service, message: message)))
        }
    }

    /// ≈ `parseErrorResponse(response)`: an unreadable body still becomes an `ErrorResponse` carrying the raw text.
    static func parseErrorResponse<T>(_ response: APIResponse<T>) -> ErrorResponse? {
        guard let data = response.errorBody else { return nil }
        if let parsed = try? JSONDecoder().decode(ErrorResponse.self, from: data) { return parsed }
        return ErrorResponse(
            httpStatusCode: response.code,
            message: "Error parsing error response: \(String(decoding: data, as: UTF8.self))",
            serviceErrorCode: response.code
        )
    }

    /// Safe call + mapping in one ≈ `mappedApiCall(mapper) { api.getX() }`.
    static func mappedAPICall<M: Mapper>(
        mapper: M,
        _ execute: @Sendable () async throws -> APIResponse<M.Input>
    ) async -> AppResult<M.Output> where M.Input: Sendable, M.Output: Sendable {
        await safeCall(execute).map { mapper.map($0) }
    }
}
