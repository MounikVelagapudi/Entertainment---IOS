import Observation

/// ≈ `sealed interface MovieReviewsUiState`.
enum MovieReviewsUiState: Equatable, Sendable {
    case loading
    case success([MovieReview])
    case empty
    case error(String)
}

/// ≈ `sealed interface AiTakeUiState`.
enum AiTakeUiState: Equatable, Sendable {
    /// Reviews not loaded yet, or failed: no card.
    case hidden
    case notEnoughReviews
    case idle(reviewCount: Int)
    /// `take` is nil until the first chunk lands.
    case streaming(AiTake?)
    case done(AiTake)
    case error(String)
}

let aiTakeErrorMessage = "Couldn't create a summary right now."
let aiTakeEmptyMessage = "The AI didn't return a summary. Try again."
let aiTakeDisabledMessage = "AI summaries aren't available right now."
let aiTakeQuotaMessage = "AI summary limit reached. Try again later."
let aiTakeBlockedMessage = "These reviews can't be summarized."

/// Reviews list + the on-demand AI Take ≈ Android's `@HiltViewModel class MovieReviewsViewModel`.
@MainActor
@Observable
final class MovieReviewsViewModel {
    private(set) var uiState: MovieReviewsUiState = .loading
    private(set) var aiTakeState: AiTakeUiState = .hidden

    @ObservationIgnored private let getMovieReviews: GetMovieReviewsUseCase
    @ObservationIgnored private let getAiTake: GetAiTakeUseCase
    @ObservationIgnored private var movieId: Int?
    @ObservationIgnored private var loadJob: Task<Void, Never>?
    @ObservationIgnored private var aiTakeJob: Task<Void, Never>?

    init(getMovieReviews: GetMovieReviewsUseCase, getAiTake: GetAiTakeUseCase) {
        self.getMovieReviews = getMovieReviews
        self.getAiTake = getAiTake
    }

    /// Idempotent per movie -- the screen's `.task` can run again when the view reappears.
    @discardableResult
    func load(movieId: Int) -> Task<Void, Never>? {
        if self.movieId == movieId { return nil }
        self.movieId = movieId
        return fetch(movieId)
    }

    @discardableResult
    func retry() -> Task<Void, Never>? {
        movieId.map(fetch)
    }

    /// User-triggered, never automatic. Also serves as retry and regenerate.
    @discardableResult
    func generateAiTake() -> Task<Void, Never>? {
        guard case .success(let reviews) = uiState, getAiTake.canSummarize(reviews) else { return nil }
        aiTakeJob?.cancel()
        aiTakeState = .streaming(nil)
        let job = Task {
            var latest: AiTake?
            for await result in getAiTake(reviews) {
                if Task.isCancelled { return } // a newer request owns the state now ≈ `onCompletion { if (cause != null) return }`
                switch result {
                case .success(let take):
                    latest = take
                    aiTakeState = .streaming(take)
                case .error(let error), .failure(let error):
                    aiTakeState = .error(Self.aiTakeMessage(error))
                    return
                }
            }
            if Task.isCancelled { return }
            if let latest, !latest.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                aiTakeState = .done(latest)
            } else {
                aiTakeState = .error(aiTakeEmptyMessage)
            }
        }
        aiTakeJob = job
        return job
    }

    private func fetch(_ movieId: Int) -> Task<Void, Never> {
        loadJob?.cancel()
        aiTakeJob?.cancel()
        uiState = .loading
        aiTakeState = .hidden
        let job = Task {
            let result = await getMovieReviews(movieId)
            // Cancelled (screen left, Retry tapped again): keep whatever is showing ≈ letting CancellationException pass.
            if Task.isCancelled || result.appError?.isCancellation == true { return }
            let state: MovieReviewsUiState = switch result {
            case .success(let reviews): reviews.isEmpty ? .empty : .success(reviews)
            case .error(let error), .failure(let error): .error(Self.message(error))
            }
            uiState = state
            if case .success(let reviews) = state {
                aiTakeState = getAiTake.canSummarize(reviews) ? .idle(reviewCount: reviews.count) : .notEnoughReviews
            }
        }
        loadJob = job
        return job
    }

    /// ≈ `AppError.toAiTakeMessage()`.
    static func aiTakeMessage(_ error: AppError) -> String {
        switch error {
        case .ai(.serviceDisabled): aiTakeDisabledMessage
        case .ai(.quotaExceeded): aiTakeQuotaMessage
        case .ai(.blocked): aiTakeBlockedMessage
        default: aiTakeErrorMessage
        }
    }

    /// ≈ `AppError.toMessage()`. The server message can be TMDB's raw body, so only the code is shown.
    static func message(_ error: AppError) -> String {
        switch error {
        case .network(.noInternetError), .network(.connectionError): "No internet connection"
        case .network(.timeoutError): "Request timed out"
        case .api(.unAuthenticatedError(let code, _, _)): "Couldn't load reviews (\(code))"
        case .apiFailure(.serverFailure(let code, _, _)), .apiFailure(.notFoundFailure(let code, _, _)),
             .apiFailure(.internalServerFailure(let code, _, _)): "Couldn't load reviews (\(code))"
        default: "Couldn't load reviews"
        }
    }
}
