// REVIEWS › Presentation: `MovieReviewsViewModel` (reviews list + AI Take card states).
// ≈ Android's `MovieReviewsViewModelTest` + `MovieReviewsViewModelAiTakeTest`.
// `@MainActor` on the suite ≈ `Dispatchers.setMain(StandardTestDispatcher())`: the VM is main-thread only.

import Foundation
import Testing
@testable import Home

/// ≈ `MovieReviewsViewModelTest` + `MovieReviewsViewModelAiTakeTest`.
@MainActor
@Suite struct MovieReviewsViewModelTests {
    let api = FakeReviewsAPI()
    let generator = FakeAiTextGenerator()

    private func viewModel() -> MovieReviewsViewModel {
        MovieReviewsViewModel(getMovieReviews: GetMovieReviewsUseCase(reviewsRepo: ReviewsRepoImpl(reviewsAPI: api)),
                              getAiTake: GetAiTakeUseCase(generator: generator))
    }

    private func reviews(_ count: Int) {
        api.respond = { _ in .ok(ReviewsDTO(results: (0..<count).map { ReviewData.row("r\($0)", content: "Review \($0).") })) }
    }

    @Test func `starts in Loading with the card hidden`() {
        let vm = viewModel()
        #expect(vm.uiState == .loading && vm.aiTakeState == .hidden)
    }

    @Test func `load emits Success with the reviews, and an empty list maps to Empty`() async {
        reviews(2)
        let vm = viewModel()
        await vm.load(movieId: 1)?.value
        guard case .success(let list) = vm.uiState else { Issue.record("not success"); return }
        #expect(list.count == 2)
        reviews(0)
        await vm.load(movieId: 2)?.value
        #expect(vm.uiState == .empty)
    }

    @Test(arguments: [
        (APIResponse<ReviewsDTO>(code: 401, body: nil, errorBody: Data("secret raw body".utf8)), "Couldn't load reviews (401)"),
        (APIResponse<ReviewsDTO>(code: 503, body: nil, errorBody: Data("x".utf8)), "Couldn't load reviews (503)"),
    ])
    func `API errors show only the HTTP code, never the raw server message`(response: APIResponse<ReviewsDTO>, message: String) async {
        api.respond = { _ in response }
        let vm = viewModel()
        await vm.load(movieId: 1)?.value
        #expect(vm.uiState == .error(message))
    }

    @Test(arguments: [(URLError.Code.notConnectedToInternet, "No internet connection"), (.cannotConnectToHost, "No internet connection"),
                      (.timedOut, "Request timed out"), (.badServerResponse, "Couldn't load reviews")])
    func `network errors get short messages`(code: URLError.Code, message: String) async {
        api.respond = { _ in throw URLError(code) }
        let vm = viewModel()
        await vm.load(movieId: 1)?.value
        #expect(vm.uiState == .error(message))
        #expect(vm.aiTakeState == .hidden) // reviews error keeps the card hidden
    }

    @Test func `repeated load with the same id fetches exactly once, a different id fetches again`() async {
        reviews(1)
        let vm = viewModel()
        await vm.load(movieId: 1)?.value
        #expect(vm.load(movieId: 1) == nil)
        await vm.load(movieId: 2)?.value
        #expect(api.movieIds == [1, 2])
    }

    @Test func `retry before any load is a no-op, after an error it refetches`() async {
        let vm = viewModel()
        #expect(vm.retry() == nil)
        api.respond = { _ in throw URLError(.badServerResponse) }
        await vm.load(movieId: 1)?.value
        reviews(2)
        await vm.retry()?.value
        guard case .success = vm.uiState else { Issue.record("retry didn't recover"); return }
    }

    // MARK: AI Take

    @Test func `two or more reviews show the Idle card with the count`() async {
        reviews(3)
        let vm = viewModel()
        await vm.load(movieId: 1)?.value
        #expect(vm.aiTakeState == .idle(reviewCount: 3))
    }

    @Test func `a single review shows NotEnoughReviews and never calls the model`() async {
        reviews(1)
        let vm = viewModel()
        await vm.load(movieId: 1)?.value
        #expect(vm.aiTakeState == .notEnoughReviews)
        #expect(vm.generateAiTake() == nil && generator.requests.isEmpty)
    }

    @Test func `generate before reviews load does nothing`() {
        #expect(viewModel().generateAiTake() == nil)
    }

    @Test func `generate streams partial takes then lands on Done`() async {
        reviews(2)
        generator.chunks = [.success("SUMMARY: Loved it. "), .success("LOVED: cast")]
        let vm = viewModel()
        await vm.load(movieId: 1)?.value
        let job = vm.generateAiTake()
        #expect(vm.aiTakeState == .streaming(nil))
        await job?.value
        guard case .done(let take) = vm.aiTakeState else { Issue.record("not done"); return }
        #expect(take.summary == "Loved it." && take.loved == "cast")
    }

    @Test(arguments: [(AppResult<String>.error(.ai(.quotaExceeded)), aiTakeQuotaMessage),
                      (.error(.ai(.serviceDisabled)), aiTakeDisabledMessage),
                      (.error(.ai(.blocked)), aiTakeBlockedMessage),
                      (.failure(.networkFailure(.unknownFailure)), aiTakeErrorMessage)])
    func `model errors show their message, not Done`(error: AppResult<String>, message: String) async {
        reviews(2)
        generator.chunks = [.success("SUMMARY: partial"), error]
        let vm = viewModel()
        await vm.load(movieId: 1)?.value
        await vm.generateAiTake()?.value
        #expect(vm.aiTakeState == .error(message))
    }

    @Test func `empty model reply is an error, not a blank card`() async {
        reviews(2)
        generator.chunks = []
        let vm = viewModel()
        await vm.load(movieId: 1)?.value
        await vm.generateAiTake()?.value
        #expect(vm.aiTakeState == .error(aiTakeEmptyMessage))
    }

    @Test func `loading another movie resets the take`() async {
        reviews(2)
        generator.chunks = [.success("SUMMARY: x")]
        let vm = viewModel()
        await vm.load(movieId: 1)?.value
        await vm.generateAiTake()?.value
        let job = vm.load(movieId: 2)
        #expect(vm.aiTakeState == .hidden && vm.uiState == .loading)
        await job?.value
        #expect(vm.aiTakeState == .idle(reviewCount: 2))
    }
}

@MainActor
@Suite struct ReviewsCancellationTests {
    @Test func `a cancelled reviews request keeps the current screen instead of showing an error`() async {
        let api = FakeReviewsAPI()
        api.respond = { _ in throw URLError(.cancelled) }
        let vm = MovieReviewsViewModel(getMovieReviews: GetMovieReviewsUseCase(reviewsRepo: ReviewsRepoImpl(reviewsAPI: api)),
                                       getAiTake: GetAiTakeUseCase(generator: FakeAiTextGenerator()))
        await vm.load(movieId: 1)?.value
        #expect(vm.uiState == .loading)   // before the fix: .error("Couldn't load reviews")
    }
}
