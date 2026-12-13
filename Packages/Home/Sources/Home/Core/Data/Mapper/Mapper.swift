// DATA LAYER › Mapper contracts. Every place data changes shape has a mapper:
//
//   server JSON (DTO) ──DataMapper──▶ Domain model ──RecordMapper──▶ database row (MovieRecord)
//                                         ▲                               │
//                                         └──────────RecordMapper─────────┘   (reading the cache back)
//   Domain model ──`toMediaUiModel`──▶ UI model   (Presentation's own mapping, in HomeUiState.swift)
//
// These protocols live in DATA (not Domain), because only Data knows DTOs and database rows exist.
// Domain models stay small: only the fields the app actually uses. The DTO keeps everything the server sends.

/// DTO → Domain ≈ your Android `interface Mapper<I, O> { fun map(input: I): O }`.
/// **`associatedtype`** = a protocol's own type parameter (Swift protocols aren't written `Mapper<I, O>`).
protocol Mapper: Sendable {
    associatedtype Input
    associatedtype Output
    func map(_ input: Input) -> Output
}

/// Domain ⇄ database row, both directions ≈ Android's `fun Movie.toEntity()` + `fun MovieEntity.toDomain()`.
/// `sortOrder` keeps the server's order when the cache is read back.
protocol RecordMapper: Sendable {
    associatedtype Domain: Sendable
    func toRecord(_ item: Domain, sortOrder: Int) -> MovieRecord
    func toDomain(_ record: MovieRecord) -> Domain
}
