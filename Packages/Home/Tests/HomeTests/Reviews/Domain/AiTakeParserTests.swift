// REVIEWS › Domain › AI Take: parsing the model's labelled reply ≈ Android's `AiTakeParserTest`.

import Foundation
import Testing
@testable import Home

@Suite struct AiTakeParserTests {
    let parser = AiTakeParser()

    @Test func `parses all three labelled sections`() {
        #expect(parser.parse("SUMMARY: Tense. LOVED: score, cast DISLIKED: ending")
                == ParsedTake(summary: "Tense.", loved: "score, cast", disliked: "ending"))
    }

    @Test func `partial stream with only the summary so far`() {
        #expect(parser.parse("SUMMARY: Most viewers") == ParsedTake(summary: "Most viewers", loved: nil, disliked: nil))
    }

    @Test func `reply without labels becomes the summary`() {
        #expect(parser.parse("  Just a sentence.  ") == ParsedTake(summary: "Just a sentence.", loved: nil, disliked: nil))
    }

    @Test func `none mentioned becomes null`() {
        #expect(parser.parse("SUMMARY: ok\nLOVED: none mentioned.\nDISLIKED: None Mentioned").loved == nil)
        #expect(parser.parse("SUMMARY: ok\nLOVED: none mentioned.\nDISLIKED: None Mentioned").disliked == nil)
    }

    @Test func `a repeated label ends the previous section (one take per review)`() {
        let raw = "SUMMARY: Pretty.\nLOVED: visuals\nDISLIKED: pacing\n\nSUMMARY: Thin story.\nLOVED: cast\nDISLIKED: ending"
        #expect(parser.parse(raw) == ParsedTake(summary: "Pretty.", loved: "visuals", disliked: "pacing"))
    }

    @Test func `markdown bold around labels is ignored and labels match case-insensitively`() {
        #expect(parser.parse("**Summary:** Good\n**loved:** music") == ParsedTake(summary: "Good", loved: "music", disliked: nil))
    }
}
