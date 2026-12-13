import Foundation
import SwiftData

/// Builds and holds the POS module's objects ≈ Android's Hilt `PosModule` (`@Provides @Singleton ...`) +
/// the `@Inject` constructors. Swift has no Hilt, so wiring is written by hand here, once.
///
/// `public` because the app needs `PosContainer.shared` (≈ Hilt's SingletonComponent for this module).
/// `@MainActor` because it's created and used from UI code.
@MainActor
public final class PosContainer {

    /// The one app-wide instance ≈ `@Singleton` scope. **`static let`** is created lazily, once, thread-safely.
    public static let shared = PosContainer()

    let catalog = ProductCatalog()
    let backend = MockBackend()
    let scanSettings = ScanSimulatorSettings()
    let networkMonitor = SystemNetworkMonitor()
    let dao: TransactionDao
    let api: any PosAPI
    let payments: any PaymentProcessor
    let scheduler: PosSyncScheduler
    let repository: any PosRepository
    let scanner: any BarcodeScanner
    /// ≈ `@Binds bindMerchantBackend(impl: SandboxMerchantBackend)`. The catalog plays the backend's price list.
    let merchantBackend: any MerchantBackend

    /// `inMemory: true` ≈ an in-memory Room database (handy for previews / UI tests).
    init(inMemory: Bool = false) {
        // ≈ `@Provides fun provideDatabase(...)`. `try!`: the app can't work without its database, so crash loudly
        // ≈ Room throwing on open. (No destructive fallback: unsynced sales must never be wiped silently.)
        let modelContainer = try! PosDatabase.make(inMemory: inMemory)
        dao = TransactionDao(modelContainer: modelContainer)

        // ≈ `@PosClient OkHttpClient` with `MockPosInterceptor` + Retrofit `PosApi`.
        MockPosURLProtocol.register(MockPosServer(backend: backend), host: URLSessionPosAPI.baseURL.host()!)
        api = URLSessionPosAPI(baseURL: URLSessionPosAPI.baseURL, session: MockPosURLProtocol.makeSession())

        payments = SimulatedPaymentProcessor(api: api, networkMonitor: networkMonitor)
        let worker = PosSyncWorker(dao: dao, api: api, payments: payments)
        scheduler = PosSyncScheduler(networkMonitor: networkMonitor) { attempt in await worker.doWork(runAttemptCount: attempt) }
        repository = OfflineFirstPosRepository(dao: dao, syncScheduler: scheduler)
        scanner = SimulatedBarcodeScanner(catalog: catalog, settings: scanSettings)
        merchantBackend = SandboxMerchantBackend(priceList: catalog)
    }

    // ≈ `hiltViewModel()` for each screen.
    func makePosViewModel() -> PosViewModel {
        PosViewModel(scanner: scanner, catalog: catalog, repository: repository, payments: payments,
                     merchantBackend: merchantBackend, networkMonitor: networkMonitor)
    }

    func makeActivityViewModel() -> ActivityViewModel {
        ActivityViewModel(repository: repository)
    }

    func makeTransactionDetailViewModel(id: String) -> TransactionDetailViewModel {
        TransactionDetailViewModel(id: id, repository: repository, resolver: ConflictResolver(repository: repository, payments: payments))
    }

    func makeSyncLabViewModel() -> SyncLabViewModel {
        SyncLabViewModel(networkMonitor: networkMonitor, scheduler: scheduler, backend: backend, scanSettings: scanSettings, catalog: catalog)
    }
}
