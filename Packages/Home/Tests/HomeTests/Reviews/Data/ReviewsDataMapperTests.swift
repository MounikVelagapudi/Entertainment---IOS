// REVIEWS › Data › Mapper: reviews JSON → `MovieReview` ≈ Android's `ReviewsDataMapperTest`.

import Foundation
import Testing
@testable import Home

@Suite struct ReviewsDataMapperTests {
    let mapper = ReviewsDataMapper()

    @Test func `maps a full review row to the domain model`() {
        #expect(mapper.map(ReviewsDTO(results: [ReviewData.row("r1")]))
                == [MovieReview(id: "r1", author: "Ann", rating: 7, content: "Great film.", createdAt: "2024-05-12T10:15:30.000Z")])
    }

    @Test func `null and empty results map to an empty list`() {
        #expect(mapper.map(ReviewsDTO()) == [])
        #expect(mapper.map(ReviewsDTO(results: [])) == [])
    }

    @Test func `null rows and rows without an id are dropped`() {
        #expect(mapper.map(ReviewsDTO(results: [nil, ReviewData.row(nil), ReviewData.row("ok")])).map(\.id) == ["ok"])
    }

    @Test func `author falls back to author_details username`() {
        #expect(mapper.map(ReviewsDTO(results: [ReviewData.row("r", author: nil, username: "moviebuff42")])).first?.author == "moviebuff42")
    }

    @Test func `missing optional fields default to empty strings and null rating`() {
        let review = mapper.map(ReviewsDTO(results: [ReviewResultDTO(id: "r")])).first
        #expect(review == MovieReview(id: "r", author: "", rating: nil, content: "", createdAt: ""))
    }

    @Test func `tmdb json decodes with snake case keys`() throws {
        let json = #"{"id":550,"page":1,"results":[{"author":"x","author_details":{"username":"u","rating":9.0},"content":"c","created_at":"2020-01-01T00:00:00Z","id":"abc"}],"total_pages":1,"total_results":1}"#
        let dto = try JSONDecoder().decode(ReviewsDTO.self, from: Data(json.utf8))
        #expect(mapper.map(dto).first?.rating == 9.0)
    }
}
