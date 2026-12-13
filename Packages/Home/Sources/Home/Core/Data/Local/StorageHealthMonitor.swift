/// App-wide flag for "the database can't be trusted any more" (full disk, broken file, ...).
/// Once set, every offline-first repository stops using SwiftData and serves its in-memory buffer for the rest of
/// the run. ≈ Android's `@Singleton class StorageHealthMonitor`.
final class StorageHealthMonitor: Sendable {
    let compromised = StateStream(false)

    var isCompromised: Bool { compromised.value }

    func reportFailure(_ error: Error) {
        print("StorageHealthMonitor: storage compromised, switching to RAM fallback: \(error)") // ≈ Log.e
        compromised.set(true)
    }
}
