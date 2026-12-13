// CORE › AI: the REAL on-device model. Opt-in (needs macOS 26 + Apple Intelligence), like an Android test that only
// runs on a device with Gemini Nano. Run with: HOME_ON_DEVICE_AI=1 swift test --filter FoundationModelsTextGeneratorTests

import Foundation
import Testing
@testable import Home

/// The real on-device generator, only when this Mac can run Apple's model ≈ a device-only instrumented test.
@Suite struct FoundationModelsTextGeneratorTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HOME_ON_DEVICE_AI"] != nil, "set HOME_ON_DEVICE_AI=1 to run"))
    func `the on-device model streams a labelled summary`() async {
        let reviews = [ReviewData.review("a", rating: 8, content: "Gorgeous visuals and a stirring score. The pacing drags in the middle."),
                       ReviewData.review("b", rating: 6, content: "Great cast, but the ending felt rushed and the story was thin.")]
        var last: AppResult<AiTake>?
        for await item in GetAiTakeUseCase(generator: FoundationModelsTextGenerator())(reviews) { last = item }
        guard case .success(let take) = last else { Issue.record("no take: \(String(describing: last))"); return }
        print("ON-DEVICE AI TAKE:", take)
        #expect(!take.summary.isEmpty && take.backend == .onDevice)
    }
}
