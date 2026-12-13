// MOVIES › Data › Mapper: TMDB DTO → Domain, and Domain ⇄ database row, for Trending / Popular / Top Rated.
// ≈ Android's `TrendingDataMapperTest`, `PopularMovieDataMapperTest`, `TopRatedDataMapperTest`. Pure functions: no async, no fakes.

import Foundation
import Testing
@testable import Home

@Suite struct MapperTests {
    /// TMDB can send `null` rows and rows without an id. Every mapper must drop them ≈ `mapNotNull` on each list.
    @Test func `popular and top rated also drop null rows and rows without an id`() {
        var dto = TestData.page([1])
        dto.results?.append(nil)                       // a `null` row in the JSON array
        dto.results?.append(MovieResultDTO(id: nil))   // a row without an id
        #expect(PopularMovieDataMapper().map(dto).results.map(\.id) == [1])
        #expect(TopRatedDataMapper().map(dto).results.map(\.id) == [1])
    }

    @Test func `missing page numbers default to zero for every list`() {
        let empty = MovieListDTO()
        #expect(TrendingDataMapper().map(empty).totalPages == 0)
        #expect(TopRatedDataMapper().map(empty) == TopRatedDomainModel(page: 0, results: [], totalPages: 0, totalResults: 0))
    }

    @Test func `given rows with and without ids then only rows with ids survive and gaps get defaults`() {
        var dto = TestData.page([1, nil, 2])
        dto.results?.append(nil)
        dto.results?.append(MovieResultDTO(id: 3))
        let model = TrendingDataMapper().map(dto)
        #expect(model.results.map(\.id) == [1, 2, 3])
        let bare = model.results[2]
        #expect(bare == TrendingMovie(id: 3, title: "", overview: "", posterPath: "", releaseDate: "", voteAverage: 0))
    }

    @Test func `given an empty dto then pages and totals default to zero`() {
        let model = PopularMovieDataMapper().map(MovieListDTO())
        #expect(model == PopularMoviesDomainModel(page: 0, results: [], totalPages: 0, totalResults: 0))
    }

    @Test func `the mapper keeps only the fields the app shows`() {
        // The DTO has adult, genreIds, popularity, voteCount, … The domain model has just these six.
        let movie = TrendingDataMapper().map(TestData.page([5])).results[0]
        #expect(movie == TrendingMovie(id: 5, title: "Movie 5", overview: "Overview 5", posterPath: "/p5.jpg",
                                       releaseDate: "2024-01-01", voteAverage: 7.25))
    }

    @Test func `top rated has no overview, like Android`() {
        let movie = TopRatedDataMapper().map(TestData.page([5])).results[0]
        #expect(movie == TopRatedMovie(id: 5, title: "Movie 5", posterPath: "/p5.jpg", releaseDate: "2024-01-01", voteAverage: 7.25))
    }

    @Test func `popular keeps its overview for the info sheet`() {
        #expect(PopularMovieDataMapper().map(TestData.page([5])).results[0].overview == "Overview 5")
    }

    /// Writing to the cache and reading it back gives the same movie ≈ a Room entity round-trip test.
    @Test func `every record mapper round-trips through a database row`() {
        let trending = TrendingDataMapper().map(TestData.page([1])).results[0]
        let popular = PopularMovieDataMapper().map(TestData.page([2])).results[0]
        let topRated = TopRatedDataMapper().map(TestData.page([3])).results[0]
        #expect(TrendingRecordMapper().toDomain(TrendingRecordMapper().toRecord(trending, sortOrder: 4)) == trending)
        #expect(PopularRecordMapper().toDomain(PopularRecordMapper().toRecord(popular, sortOrder: 4)) == popular)
        #expect(TopRatedRecordMapper().toDomain(TopRatedRecordMapper().toRecord(topRated, sortOrder: 4)) == topRated)
        #expect(TrendingRecordMapper().toRecord(trending, sortOrder: 4).sortOrder == 4)
    }

    @Test func `given tmdb json then it decodes snake case keys`() throws {
        let json = #"{"page":1,"results":[{"id":9,"title":"X","poster_path":"/x.jpg","vote_average":6.5,"release_date":"2020-01-01","unknown":"ignored"}],"total_pages":4,"total_results":80}"#
        let dto = try JSONDecoder().decode(MovieListDTO.self, from: Data(json.utf8))
        #expect(dto.totalPages == 4 && dto.results?.first??.posterPath == "/x.jpg" && dto.results?.first??.voteAverage == 6.5)
    }
}
