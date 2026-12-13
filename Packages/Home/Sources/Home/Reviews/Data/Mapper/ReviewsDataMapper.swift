// DATA › Mapper: reviews JSON → Domain `MovieReview` ≈ Android's `ReviewsDataMapper : Mapper<ReviewsDTO, List<MovieReview>>`.
// Keeps only what the Reviews screen shows (author, rating, text, date). Drops `url`, `updated_at`, `avatar_path`, `page`…
// Reviews aren't cached, so there's no RecordMapper here.

/// ≈ `class ReviewsDataMapper : Mapper<ReviewsDTO, List<MovieReview>>`.
struct ReviewsDataMapper: Mapper {
    func map(_ input: ReviewsDTO) -> [MovieReview] {
        (input.results ?? []).compactMap { result -> MovieReview? in
            // No id means no stable list key, so the row is dropped.
            guard let result, let id = result.id else { return nil }
            return MovieReview(
                id: id,
                author: result.author ?? result.authorDetails?.username ?? "",
                rating: result.authorDetails?.rating,
                content: result.content ?? "",
                createdAt: result.createdAt ?? ""
            )
        }
    }
}
