// DATA › Mapper: Domain ⇄ database row ≈ Android's `TopRatedMovie.toEntity()` / `TopRatedMovieEntity.toDomain()`.
// Writing to the cache uses `toRecord`; reading it back uses `toDomain`. The Domain model never sees the database.

struct TopRatedRecordMapper: RecordMapper {
    func toRecord(_ item: TopRatedMovie, sortOrder: Int) -> MovieRecord {
        MovieRecord(id: item.id, title: item.title, posterPath: item.posterPath,
                    releaseDate: item.releaseDate, voteAverage: item.voteAverage, sortOrder: sortOrder)
    }

    func toDomain(_ record: MovieRecord) -> TopRatedMovie {
        TopRatedMovie(id: record.id, title: record.title, posterPath: record.posterPath,
                  releaseDate: record.releaseDate, voteAverage: record.voteAverage)
    }
}
