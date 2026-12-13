import Foundation
import SwiftData

/// What `OfflineFirstCache` needs from storage ≈ Android's `interface OfflineCacheDao<Entity>`.
/// A protocol so tests can swap in a DAO that throws (≈ mocking a corrupt Room database).
protocol OfflineCacheDao: Sendable {
    /// Bumps after every write ≈ Room's invalidation tracker behind `observeAll(): Flow`.
    var changes: StateStream<Int> { get }
    func observeAllNow(_ list: MovieList) async throws -> [MovieRecord] // `SELECT * ... ORDER BY sortOrder`
    func findById(_ list: MovieList, id: Int) async throws -> MovieRecord?
    func count(_ list: MovieList) async throws -> Int
    /// Insert, or replace rows with the same id ≈ `@Insert(onConflict = REPLACE)` inside `@Transaction`.
    func addDataToCache(_ list: MovieList, _ records: [MovieRecord]) async throws
}

/// The SwiftData DAO ≈ `TrendingMoviesDao` + `PopularMoviesDao` + `TopRatedDao`.
/// **`@ModelActor`** = an actor with its own `modelContext`, so all database work happens on one thread.
@ModelActor
actor MovieCacheDao: OfflineCacheDao {
    nonisolated let changes = StateStream(0)

    func observeAllNow(_ list: MovieList) throws -> [MovieRecord] {
        let raw = list.rawValue
        let descriptor = FetchDescriptor<MovieEntity>(predicate: #Predicate { $0.list == raw }, sortBy: [SortDescriptor(\.sortOrder)])
        return try modelContext.fetch(descriptor).map(\.record)
    }

    func findById(_ list: MovieList, id: Int) throws -> MovieRecord? {
        try entity(list, id: id)?.record
    }

    func count(_ list: MovieList) throws -> Int {
        let raw = list.rawValue
        return try modelContext.fetchCount(FetchDescriptor<MovieEntity>(predicate: #Predicate { $0.list == raw }))
    }

    func addDataToCache(_ list: MovieList, _ records: [MovieRecord]) throws {
        for record in records {
            if let existing = try entity(list, id: record.id) {
                existing.update(from: record) // ≈ REPLACE
            } else {
                modelContext.insert(MovieEntity(list: list, record: record))
            }
        }
        try modelContext.save() // one save = one transaction
        changes.update { $0 += 1 }
    }

    private func entity(_ list: MovieList, id: Int) throws -> MovieEntity? {
        let key = "\(list.rawValue)-\(id)"
        var descriptor = FetchDescriptor<MovieEntity>(predicate: #Predicate { $0.cacheKey == key })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }
}
