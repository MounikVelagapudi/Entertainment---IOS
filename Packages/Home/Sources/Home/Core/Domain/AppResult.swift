/// The outcome of a call ≈ Android's `sealed interface Result<D, E>` with Success / Error / Failure.
///
/// Called `AppResult` because Swift already has a built-in `Result` type. Same three cases as Android:
/// - `error`   = recoverable (retry may help)
/// - `failure` = non-recoverable
/// `<D>` is a **generic** type parameter ≈ Kotlin's `<out D>`.
enum AppResult<D: Sendable>: Sendable {
    case success(D)
    case error(AppError)
    case failure(AppError)

    /// Transforms the success value, passes errors through ≈ the `Result.map { }` extension.
    func map<R: Sendable>(_ transform: (D) throws -> R) -> AppResult<R> {
        switch self {
        case .success(let data):
            do { return .success(try transform(data)) } catch { return .failure(.networkFailure(.malformedJsonFailure)) }
        case .error(let error): return .error(error)
        case .failure(let failure): return .failure(failure)
        }
    }

    /// The error of `.error` or `.failure`, else `nil`.
    var appError: AppError? {
        switch self {
        case .success: nil
        case .error(let e), .failure(let e): e
        }
    }
}

/// `==` for tests whenever the data is `Equatable` ≈ data class equality.
/// **`extension ... where`** adds code only when the condition holds ≈ an extension fun on `Result<D : Comparable>`.
extension AppResult: Equatable where D: Equatable {}

/// What a repository streams to the UI: one stream for data + loading + error ≈ `sealed interface Resource<T>`.
enum Resource<T: Sendable>: Sendable {
    case loading
    case success(T)
    case error(String)
}

extension Resource: Equatable where T: Equatable {}

