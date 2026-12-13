// DATA › Mapper: Domain ⇄ database row ≈ Android's `TrendingMovie.toEntity()` / `TrendingMovieEntity.toDomain()`.
// Writing to the cache uses `toRecord`; reading it back uses `toDomain`. The Domain model never sees the database.

struct TrendingRecordMapper: RecordMapper {
    func toRecord(_ item: TrendingMovie, sortOrder: Int) -> MovieRecord {
        MovieRecord(id: item.id, title: item.title, overview: item.overview, posterPath: item.posterPath,
                    releaseDate: item.releaseDate, voteAverage: item.voteAverage, sortOrder: sortOrder)
    }

    func toDomain(_ record: MovieRecord) -> TrendingMovie {
        TrendingMovie(id: record.id, title: record.title, overview: record.overview, posterPath: record.posterPath,
                  releaseDate: record.releaseDate, voteAverage: record.voteAverage)
    }
}
