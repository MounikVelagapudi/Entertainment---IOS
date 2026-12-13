// DATA › Mapper: server JSON → Domain ≈ Android's `TopRatedDataMapper : Mapper<TopRatedDTO, TopRatedDomainModel>`.
// The ONE place that decides what the app keeps from TMDB's answer:
//   • drops rows without an id (no stable list key) ≈ `mapNotNull`
//   • fills gaps with safe defaults, so no optionals reach the UI
//   • DROPS the fields the app never shows (`adult`, `genreIds`, `popularity`, `voteCount`, …)
// If TMDB changes its JSON, only the DTO + this file change.

struct TopRatedDataMapper: Mapper {
    func map(_ input: TopRatedDTO) -> TopRatedDomainModel {
        TopRatedDomainModel(
            page: input.page ?? 0,
            // **`compactMap`** = map, then drop the `nil`s ≈ `mapNotNull`.
            results: (input.results ?? []).compactMap(map(movie:)),
            totalPages: input.totalPages ?? 0,
            totalResults: input.totalResults ?? 0
        )
    }

    /// One row; `nil` when it can't be shown ≈ `val id = dto?.id ?: return null`.
    func map(movie dto: MovieResultDTO?) -> TopRatedMovie? {
        // **`guard let`** = unwrap or leave. Two unwraps: the row itself (TMDB can send `null` rows) and its id.
        guard let dto, let id = dto.id else { return nil }
        return TopRatedMovie(
            id: id,
            title: dto.title ?? "",
            posterPath: dto.posterPath ?? "",
            releaseDate: dto.releaseDate ?? "",
            voteAverage: dto.voteAverage ?? 0
        )
    }
}
