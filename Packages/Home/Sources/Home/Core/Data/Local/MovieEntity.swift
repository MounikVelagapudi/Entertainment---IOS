import Foundation
import SwiftData
import os // OSAllocatedUnfairLock

/// Which cached list a row belongs to.
enum MovieList: String, Sendable, CaseIterable {
    case trending, popular, topRated
}

/// One cached movie row ≈ a Room `@Entity`. **`@Model`** makes this class a SwiftData table.
/// One table for all three lists; `list` says which list a row belongs to, `cacheKey` keeps rows unique per list.
/// Columns = only what the app shows. (Before, it copied every TMDB field like Android's entities; nothing read them.)
@Model
final class MovieEntity {
    @Attribute(.unique) var cacheKey: String   // "trending-550" ≈ a composite primary key
    var list: String
    var id: Int
    var title: String
    var overview: String
    var posterPath: String
    var releaseDate: String
    var voteAverage: Double
    var sortOrder: Int                          // server order, so the cache reads back in the same order

    init(list: MovieList, record: MovieRecord) {
        cacheKey = "\(list.rawValue)-\(record.id)"
        self.list = list.rawValue
        id = record.id
        title = record.title
        overview = record.overview
        posterPath = record.posterPath
        releaseDate = record.releaseDate
        voteAverage = record.voteAverage
        sortOrder = record.sortOrder
    }

    /// Upsert: same row, new values ≈ `@Insert(onConflict = REPLACE)`.
    func update(from record: MovieRecord) {
        title = record.title; overview = record.overview; posterPath = record.posterPath
        releaseDate = record.releaseDate; voteAverage = record.voteAverage; sortOrder = record.sortOrder
    }

    /// The row as a plain value that can leave the database actor safely.
    var record: MovieRecord {
        MovieRecord(id: id, title: title, overview: overview, posterPath: posterPath,
                    releaseDate: releaseDate, voteAverage: voteAverage, sortOrder: sortOrder)
    }
}

/// A database row as a plain `Sendable` value. `@Model` objects are tied to their database context (≈ Room entities
/// you shouldn't hand to the UI), so the DAO returns these instead. The feature `RecordMapper`s convert them.
struct MovieRecord: Sendable, Equatable {
    var id: Int
    var title = ""
    var overview = ""
    var posterPath = ""
    var releaseDate = ""
    var voteAverage = 0.0
    var sortOrder = 0
}

enum HomeDatabase {
    static let schema = Schema([MovieEntity.self])

    /// Lets only one database be created at a time ≈ a Kotlin `Mutex` / `synchronized(lock) { }`.
    /// **`OSAllocatedUnfairLock`**: Apple's small, fast lock.
    private static let creationLock = OSAllocatedUnfairLock()

    /// The store is named `home_movies_v2` since the columns were trimmed. It's only a cache, so starting a fresh
    /// file is simpler and safer than migrating the old one ≈ `fallbackToDestructiveMigration()` in Room.
    static func make(inMemory: Bool = false) throws -> ModelContainer {
        // Core Data (which SwiftData runs on) can crash when two databases with the same schema are set up at the
        // SAME moment: both threads write into one shared internal dictionary while building the tables
        // (seen as EXC_BAD_ACCESS in `-[NSSQLEntity_DerivedAttributesExtension _generateTriggerSQL]`).
        // The app opens one database at launch, so it never happens there, but parallel tests each open their own
        // in-memory database and hit it about 1 run in 15. Creating them one at a time removes the race; once
        // created, the databases are used in parallel as before.
        try creationLock.withLockUnchecked {
            try ModelContainer(for: schema, configurations: [ModelConfiguration("home_movies_v2", schema: schema, isStoredInMemoryOnly: inMemory)])
        }
    }
}
