// REVIEWS › Domain › AI Take: the use case streaming parsed takes from a FAKE model ≈ Android's `GetAiTakeUseCaseTest`.

import Foundation
import Testing
@testable import Home

@Suite struct GetAiTakeUseCaseTests {
    let reviews = [ReviewData.review("a", content: "Loved the music."), ReviewData.review("b", content: "Too long.")]

    private func collect(_ stream: AsyncStream<AppResult<AiTake>>) async -> [AppResult<AiTake>] {
        var all: [AppResult<AiTake>] = []
        for await item in stream { all.append(item) }
        return all
    }

    @Test func `emits a parsed take per chunk, ending with the full take, and reports its backend`() async {
        let generator = FakeAiTextGenerator()
        generator.chunks = [.success("SUMMARY: Mixed. "), .success("LOVED: music "), .success("DISLIKED: length")]
        let results = await collect(GetAiTakeUseCase(generator: generator)(reviews))
        #expect(results.count == 3)
        guard case .success(let last) = results.last else { Issue.record("no take"); return }
        #expect(last == AiTake(summary: "Mixed.", loved: "music", disliked: "length", usedReviews: 2, totalReviews: 2, backend: .onDevice))
    }

    @Test func `prompt contains the review text`() async {
        let generator = FakeAiTextGenerator()
        _ = await collect(GetAiTakeUseCase(generator: generator)(reviews))
        #expect(generator.requests.first?.prompt.contains("Loved the music.") == true)
    }

    @Test func `generator error item is passed through after the chunks`() async {
        let generator = FakeAiTextGenerator()
        generator.chunks = [.success("SUMMARY: x"), .error(.ai(.quotaExceeded))]
        let results = await collect(GetAiTakeUseCase(generator: generator)(reviews))
        #expect(results.last?.appError == .ai(.quotaExceeded))
    }

    @Test func `needs at least two non-blank reviews`() {
        let useCase = GetAiTakeUseCase(generator: FakeAiTextGenerator())
        #expect(!useCase.canSummarize([ReviewData.review("a"), ReviewData.review("b", content: " ")]))
        #expect(useCase.canSummarize(reviews))
    }
}
