// Plain Swift: no SwiftUI, no URLSession, no SwiftData. ≈ Android's `core/domain/AppError.kt`.
//
// Kotlin models errors as a tree of `sealed interface`s. Swift has no sealed interfaces, so each branch is an
// **`enum`** (a closed set of cases ≈ a sealed interface with `data object`s) and `AppError` wraps them.

/// Every error the Home tab can report ≈ `sealed interface AppError`.
/// `Error` = can be thrown; `Equatable` = can be compared in tests (≈ data class equals).
enum AppError: Error, Equatable, Sendable, CustomStringConvertible {
    case network(NetworkError)
    case networkFailure(NetworkFailure)
    case api(APIError)
    case apiFailure(APIFailure)
    case data(DataError)
    case ai(AiError)

    /// What the screen shows. Kotlin shows `error.toString()` (e.g. "NoInternetError"); this gives the same text.
    var description: String {
        switch self {
        case .network(let e): "\(e)"
        case .networkFailure(let e): "\(e)"
        case .api(let e): "\(e)"
        case .apiFailure(let e): "\(e)"
        case .data(let e): "\(e)"
        case .ai(let e): "\(e)"
        }
    }
}

/// Can be recovered by a refresh ≈ `sealed interface NetworkError`.
enum NetworkError: Equatable, Sendable, CustomStringConvertible {
    case noInternetError, timeoutError, connectionError, emptyResponseError

    var description: String {
        switch self {
        case .noInternetError: "NoInternetError"
        case .timeoutError: "TimeoutError"
        case .connectionError: "ConnectionError"
        case .emptyResponseError: "EmptyResponseError"
        }
    }
}

/// ≈ `sealed interface NetworkFailure`.
enum NetworkFailure: Equatable, Sendable, CustomStringConvertible {
    case ioFailure, emptyResponseFailure, malformedJsonFailure, unknownFailure
    /// The request was cancelled (screen left, newer request started). NOT a real failure: never store it, never show it.
    /// Android has no such case because Kotlin *rethrows* `CancellationException`, so no Result is ever made.
    /// `safeCall` returns a value instead of throwing, so iOS needs a case to say "this one doesn't count".
    case cancelled

    var description: String {
        switch self {
        case .ioFailure: "IOFailure"
        case .emptyResponseFailure: "EmptyResponseFailure"
        case .malformedJsonFailure: "MalformedJsonFailure"
        case .unknownFailure: "UnknownFailure"
        case .cancelled: "Cancelled"
        }
    }
}

/// 401 / 403 ≈ `APIError.UnAuthenticatedError`.
enum APIError: Equatable, Sendable, CustomStringConvertible {
    case unAuthenticatedError(code: Int, serviceErrorCode: Int, message: String)

    var description: String {
        switch self {
        case let .unAuthenticatedError(code, serviceErrorCode, message):
            "UnAuthenticatedError(code=\(code), serviceErrorCode=\(serviceErrorCode), message=\(message))"
        }
    }
}

/// Other HTTP errors ≈ `sealed class APIFailure`.
enum APIFailure: Equatable, Sendable, CustomStringConvertible {
    case serverFailure(code: Int, serviceErrorCode: Int, message: String)          // other 4xx / 5xx
    case notFoundFailure(code: Int, serviceErrorCode: Int, message: String)        // 404
    case internalServerFailure(code: Int, serviceErrorCode: Int, message: String)  // 500

    var description: String {
        switch self {
        case let .serverFailure(c, s, m): "ServerFailure(code=\(c), serviceErrorCode=\(s), message=\(m))"
        case let .notFoundFailure(c, s, m): "NotFoundFailure(code=\(c), serviceErrorCode=\(s), message=\(m))"
        case let .internalServerFailure(c, s, m): "InternalServerFailure(code=\(c), serviceErrorCode=\(s), message=\(m))"
        }
    }
}

/// ≈ `sealed interface DataError`.
enum DataError: Equatable, Sendable, CustomStringConvertible {
    case badDataError
    case unknownError(message: String)

    var description: String {
        switch self {
        case .badDataError: "BadDataError"
        case .unknownError(let message): "UnknownError(message=\(message))"
        }
    }
}

/// Errors from the text model ≈ `sealed interface AiError`.
enum AiError: Equatable, Sendable, CustomStringConvertible {
    case serviceDisabled // model not available on this device / not set up
    case quotaExceeded   // too many requests
    case blocked         // safety filter stopped the prompt or reply

    var description: String {
        switch self {
        case .serviceDisabled: "ServiceDisabled"
        case .quotaExceeded: "QuotaExceeded"
        case .blocked: "Blocked"
        }
    }
}

extension AppError {
    /// `true` when the call was cancelled rather than failed. Repos and view models check this and do nothing,
    /// the same way Kotlin code lets `CancellationException` pass straight through.
    var isCancellation: Bool { self == .networkFailure(.cancelled) }
}
