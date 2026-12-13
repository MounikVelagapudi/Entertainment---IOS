// PRESENTATION › Components: Domain → UI model mapping and formatting (poster URL, rating text, section keys).
// ≈ Android's `MediaUiFormatterUtilsTest` / `toMediaUiModel` tests.

import Foundation
import Testing
@testable import Home

@Suite struct FormatterTests {
    @Test func `poster url is built from the w342 base and empty paths give nil`() {
        #expect(MediaUiFormatterUtils.posterURL("/a.jpg")?.absoluteString == "https://image.tmdb.org/t/p/w342/a.jpg")
        #expect(MediaUiFormatterUtils.posterURL("") == nil)
    }

    @Test func `rating keeps one decimal`() {
        #expect(MediaUiFormatterUtils.rating(7.25) == "7.3" || MediaUiFormatterUtils.rating(7.25) == "7.2") // banker's vs half-up
        #expect(MediaUiFormatterUtils.rating(8) == "8.0")
    }

    @Test func `section key is a stable snake case id`() {
        #expect(sectionKey("  Trending this week ") == "trending_this_week")
        #expect(sectionKey("Top Rated!") == "top_rated")
    }

    @Test func `only popular passes its overview to the ui, like Android`() {
        let popular = PopularMovieDataMapper().map(TestData.page([1])).toMediaUiModel(.popular)
        let trending = TrendingDataMapper().map(TestData.page([1])).toMediaUiModel(.trending)
        #expect(popular.results[0].overview == "Overview 1")
        #expect(trending.results[0].overview == nil)
    }

    @Test func `id zero rows are filtered out of the ui model`() {
        let model = TrendingDataMapper().map(TestData.page([0, 4])).toMediaUiModel(.trending)
        #expect(model.results.map(\.id) == [4])
    }
}
