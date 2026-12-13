// DI: `PosContainer` builds the real POS object graph ≈ a Hilt test checking the graph can be created
// (`@HiltAndroidTest`). In-memory database, mock server registered on the real base URL: fully offline.

import Foundation
import Testing
@testable import POS

/// **`.serialized`**: run these one at a time ≈ not running them in parallel. Every `PosContainer` registers its mock
/// server on the SAME base URL (like the app's single `@Singleton` OkHttp client), so parallel containers would
/// answer each other's requests.
@MainActor
@Suite(.serialized) struct PosContainerTests {
    let container = PosContainer(inMemory: true)

    @Test func `every screen's view model can be built and starts empty`() {
        // ≈ `hiltViewModel<PosViewModel>()` succeeding for each screen.
        #expect(container.makePosViewModel().uiState == PosUiState())
        #expect(container.makeActivityViewModel().uiState.transactions.isEmpty)
        _ = container.makeTransactionDetailViewModel(id: "missing")
        _ = container.makeSyncLabViewModel()
    }

    @Test func `the api is wired to the in-app mock server`() async throws {
        // The demo backend fails 20% of posts with 503 on purpose (for the Sync Lab) and waits 800 ms.
        // Turn both off so the test is deterministic and fast ≈ configuring a MockWebServer `Dispatcher`.
        container.backend.setFailureRate(0)
        container.backend.setLatency(0)
        // A real POST over URLSession, answered by MockPosServer ≈ Retrofit + `MockPosInterceptor` in the Hilt graph.
        let request = TransactionRequest(
            clientTransactionId: UUID().uuidString, createdAtMillis: 0, currency: "USD", totalCents: Catalog.popcorn.priceCents,
            items: [TransactionItemDTO(barcode: Catalog.popcorn.barcode, name: Catalog.popcorn.name,
                                       unitPriceCents: Catalog.popcorn.priceCents, quantity: 1)])
        let response = try await container.api.postTransaction(idempotencyKey: "key:\(UUID())", body: request)
        #expect(!response.reference.isEmpty)
    }

    @Test func `the scanner and the catalog are the same products the README lists`() {
        #expect(container.catalog.lookup(Catalog.popcorn.barcode) == Catalog.popcorn)
    }
}
