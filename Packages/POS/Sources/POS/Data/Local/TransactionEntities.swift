import Foundation
import SwiftData

// **SwiftData** is Apple's database framework ≈ **Room**. A class marked **`@Model`** is a table ≈ `@Entity`.
// SwiftData classes aren't thread-safe, so they never leave `TransactionDao` (an actor); the rest of the app
// gets plain `Sendable` structs (`TransactionRecord`, `Transaction`) instead.

/// One sale header ≈ `@Entity(tableName = "pos_transactions") data class TransactionEntity`.
/// Enums are stored as their `String` raw value (`statusRaw`), like Room stores an enum's name.
@Model
final class TransactionEntity {
    /// **`@Attribute(.unique)`** ≈ `@PrimaryKey`: no two rows share this value.
    @Attribute(.unique) var id: String
    /// Minted once at checkout and persisted, so every retry -- even after the app is killed -- resends the same
    /// key and the backend can dedupe.
    var idempotencyKey: String
    var totalCents: Int64
    var createdAtMillis: Int64
    var statusRaw: String
    var serverReference: String?
    /// Backend error code for CONFLICT/FAILED, e.g. INVENTORY_EXHAUSTED.
    var statusReason: String?
    var conflictBarcode: String?
    var paymentMethodRaw: String
    var paymentStatusRaw: String
    var paymentReference: String?
    var cardLast4: String?
    /// Offline card auth waiting to be forwarded. Cleared once it is.
    var offlinePaymentToken: String?
    var managerOverride: Bool

    /// **`@Relationship(deleteRule: .cascade)`** ≈ a `@ForeignKey(onDelete = CASCADE)` from the child table:
    /// deleting the sale deletes its lines and events. `inverse:` names the child's back-pointer.
    @Relationship(deleteRule: .cascade, inverse: \TransactionLineEntity.transaction)
    var lines: [TransactionLineEntity] = []

    @Relationship(deleteRule: .cascade, inverse: \TransactionEventEntity.transaction)
    var events: [TransactionEventEntity] = []

    init(id: String, idempotencyKey: String, totalCents: Int64, createdAtMillis: Int64, status: SyncStatus, paymentMethod: PaymentMethod) {
        self.id = id
        self.idempotencyKey = idempotencyKey
        self.totalCents = totalCents
        self.createdAtMillis = createdAtMillis
        self.statusRaw = status.rawValue
        self.paymentMethodRaw = paymentMethod.rawValue
        self.paymentStatusRaw = PaymentStatus.none.rawValue
        self.managerOverride = false
    }
}

/// One line of a sale ≈ `TransactionLineEntity`. Name and price are a snapshot at sale time:
/// catalog price changes mustn't rewrite history.
@Model
final class TransactionLineEntity {
    /// Keeps the cart order (SwiftData relationships are unordered) ≈ Room's auto-increment `lineId`.
    var position: Int
    var barcode: String
    var name: String
    var unitPriceCents: Int64
    var quantity: Int
    var transaction: TransactionEntity?

    init(position: Int, barcode: String, name: String, unitPriceCents: Int64, quantity: Int) {
        self.position = position
        self.barcode = barcode
        self.name = name
        self.unitPriceCents = unitPriceCents
        self.quantity = quantity
    }
}

/// Append-only audit trail; what the timeline on the detail screen reads ≈ `TransactionEventEntity`.
@Model
final class TransactionEventEntity {
    /// Insert order ≈ Room's auto-increment `eventId`.
    var sequence: Int64
    var atMillis: Int64
    var type: String
    var detail: String?
    var transaction: TransactionEntity?

    init(sequence: Int64, atMillis: Int64, type: String, detail: String?) {
        self.sequence = sequence
        self.atMillis = atMillis
        self.type = type
        self.detail = detail
    }
}

// MARK: - Plain snapshots that can leave the database actor ≈ `TransactionWithLines` (@Embedded + @Relation)

struct TransactionLineRecord: Sendable, Equatable {
    let barcode: String
    let name: String
    let unitPriceCents: Int64
    let quantity: Int
}

/// A sale header + its lines, copied out of SwiftData ≈ Room's `TransactionWithLines`.
struct TransactionRecord: Sendable, Equatable {
    let id: String
    let idempotencyKey: String
    let totalCents: Int64
    let createdAtMillis: Int64
    let status: SyncStatus
    let serverReference: String?
    let statusReason: String?
    let conflictBarcode: String?
    let paymentMethod: PaymentMethod
    let paymentStatus: PaymentStatus
    let paymentReference: String?
    let cardLast4: String?
    let offlinePaymentToken: String?
    let managerOverride: Bool
    let lines: [TransactionLineRecord]

    /// ≈ `fun TransactionWithLines.toDomain()`.
    func toDomain() -> Transaction {
        Transaction(
            id: id,
            lines: lines.map { CartLine(product: Product(barcode: $0.barcode, name: $0.name, priceCents: $0.unitPriceCents), quantity: $0.quantity) },
            totalCents: totalCents,
            createdAtMillis: createdAtMillis,
            status: status,
            serverReference: serverReference,
            statusReason: statusReason,
            conflictBarcode: conflictBarcode,
            paymentMethod: paymentMethod,
            paymentStatus: paymentStatus,
            paymentReference: paymentReference,
            cardLast4: cardLast4,
            managerOverride: managerOverride
        )
    }
}

extension TransactionEntity {
    /// Copies the row out as a `Sendable` struct. `?? .pending` etc. only guard against a corrupted value.
    func toRecord() -> TransactionRecord {
        TransactionRecord(
            id: id,
            idempotencyKey: idempotencyKey,
            totalCents: totalCents,
            createdAtMillis: createdAtMillis,
            status: SyncStatus(rawValue: statusRaw) ?? .failed,
            serverReference: serverReference,
            statusReason: statusReason,
            conflictBarcode: conflictBarcode,
            paymentMethod: PaymentMethod(rawValue: paymentMethodRaw) ?? .cash,
            paymentStatus: PaymentStatus(rawValue: paymentStatusRaw) ?? .none,
            paymentReference: paymentReference,
            cardLast4: cardLast4,
            offlinePaymentToken: offlinePaymentToken,
            managerOverride: managerOverride,
            lines: lines.sorted { $0.position < $1.position }.map {
                TransactionLineRecord(barcode: $0.barcode, name: $0.name, unitPriceCents: $0.unitPriceCents, quantity: $0.quantity)
            }
        )
    }
}

/// Builds the database ≈ `Room.databaseBuilder(context, PosDatabase::class.java, "pos_transactions.db")`.
/// Separate from any other app database on purpose: these are unsynced sales, so a bad migration should fail
/// loudly rather than wipe them (no destructive fallback).
enum PosDatabase {
    static let schema = Schema([TransactionEntity.self, TransactionLineEntity.self, TransactionEventEntity.self])

    /// **`ModelContainer`** ≈ the `RoomDatabase` instance. `inMemory: true` ≈ `Room.inMemoryDatabaseBuilder` for tests.
    static func make(inMemory: Bool = false) throws -> ModelContainer {
        let configuration = inMemory
            ? ModelConfiguration("pos_transactions", schema: schema, isStoredInMemoryOnly: true)
            : ModelConfiguration("pos_transactions", schema: schema)
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}
