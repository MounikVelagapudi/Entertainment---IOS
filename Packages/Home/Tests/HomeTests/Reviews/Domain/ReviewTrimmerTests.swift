// REVIEWS › Domain › AI Take: fitting reviews into the prompt budget ≈ Android's `ReviewTrimmerTest`.

import Foundation
import Testing
@testable import Home

@Suite struct ReviewTrimmerTests {
    @Test func `rated reviews come first, then newest`() {
        let trimmed = ReviewTrimmer().trim([
            ReviewData.review("old-unrated", content: "A", created: "2020"),
            ReviewData.review("new-unrated", content: "B", created: "2024"),
            ReviewData.review("rated", rating: 5, content: "C", created: "2010"),
        ])
        #expect(trimmed.texts == ["C", "B", "A"])
    }

    @Test func `long review is cut at a word boundary with an ellipsis`() {
        #expect(ReviewTrimmer.cut("one two three four", 10) == "one two…")
    }

    @Test func `stops adding reviews once the total budget would be exceeded`() {
        let trimmer = ReviewTrimmer(totalChars: 10, charsPerReview: 100, maxReviews: 8)
        #expect(trimmer.trim([ReviewData.review("a", content: "123456"), ReviewData.review("b", content: "7890123")]).texts.count == 1)
    }

    @Test func `caps the number of reviews`() {
        let reviews = (0..<12).map { ReviewData.review("\($0)") }
        #expect(ReviewTrimmer().trim(reviews).texts.count == 8)
    }

    @Test func `blank reviews are skipped but still counted in the total`() {
        let trimmed = ReviewTrimmer().trim([ReviewData.review("a", content: "  "), ReviewData.review("b")])
        #expect(trimmed.texts == ["Good."] && trimmed.totalReviews == 2)
    }
}
