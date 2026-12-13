/// What every movie row has in common ≈ Android's `interface MediaItem` in `core/home/MediaItem.kt`.
protocol MediaItem: Sendable {
    var id: Int { get }
    var title: String { get }
    var releaseDate: String { get }
    var posterPath: String { get }
    var voteAverage: Double { get }
}

/// A page of movies ≈ `interface MediaListDomainModel`.
protocol MediaListDomainModel: Sendable {
    associatedtype Item: MediaItem
    var totalResults: Int { get }
    var totalPages: Int { get }
    var results: [Item] { get }
}
