import PaymentSDK
import SwiftUI

/// The POS tab's screens ≈ the routes in Android's `NavHost` ("pos/checkout", "pos/receipt/{id}", ...).
/// `Hashable` so it can sit in a **`NavigationStack`** path ≈ the back stack of route strings.
enum PosRoute: Hashable {
    case checkout
    case receipt(id: String)
    case activity
    case detail(id: String)
    case syncLab
}

/// POS tab: scanner -> checkout -> receipt, plus Activity / detail / Sync Lab for watching sales move through sync.
/// Scanner + checkout share one view model for the cart. ≈ Android's `PosScreen` (NavHost + PosViewModel).
public struct PosScreen: View {

    @State private var viewModel: PosViewModel
    /// The back stack ≈ `rememberNavController()`. Empty = the scanner (start destination).
    @State private var path: [PosRoute] = []
    private let container: PosContainer

    /// `public` because the app target creates it ≈ the composable being visible from `:app`.
    public init(container: PosContainer = .shared) {
        self.container = container
        _viewModel = State(initialValue: container.makePosViewModel())
    }

    public var body: some View {
        let state = viewModel.uiState
        // **`NavigationStack(path:)`** ≈ `NavHost(navController)`; `.navigationDestination(for:)` ≈ the `composable(route)` table.
        NavigationStack(path: $path) {
            ScannerScreen(
                state: state,
                onScanClick: { viewModel.onScanClick() },
                onManualEntry: viewModel.onManualEntry,
                onIncrement: viewModel.onIncrement,
                onDecrement: viewModel.onDecrement,
                onCheckoutClick: { path.append(.checkout) },  // ≈ navController.navigate(ROUTE_CHECKOUT)
                onActivityClick: { path.append(.activity) },
                onSyncLabClick: { path.append(.syncLab) }
            )
            .navigationDestination(for: PosRoute.self) { route in
                destination(route, state: state)
            }
        }
        .task { await viewModel.observe() }
        // ≈ `LaunchedEffect(state.navigateToReceipt) { navigate(receipt) { popUpTo(SCANNER) } }`.
        .onChange(of: state.navigateToReceipt) { _, id in
            guard let id else { return }
            path = [.receipt(id: id)] // back from the receipt shouldn't land on an emptied checkout
            viewModel.onReceiptNavigated()
        }
        // PaymentSDK checkout ≈ `rememberPaymentSDKCheckout(onResult)` + `sdkCheckout.launch(PaymentRequest.forPaymentIntent(...))`.
        // The SDK shows its sheet while the binding is non-nil and sets it back to nil when it closes.
        // Only the client secret goes in: the SDK reads the amount our backend fixed.
        .paymentSDKCheckout(
            request: Binding(
                get: { state.sdkCheckout.map { SdkPaymentRequest.forPaymentIntent(clientSecret: $0.clientSecret) } },
                set: { if $0 == nil { viewModel.onSdkCheckoutFinished() } }
            ),
            onResult: { result in viewModel.onPaymentSdkResult(result) }
        )
    }

    @ViewBuilder
    private func destination(_ route: PosRoute, state: PosUiState) -> some View {
        switch route {
        case .checkout:
            CheckoutScreen(
                state: state,
                onPaymentMethodSelected: viewModel.onPaymentMethodSelected,
                onTestCardSelected: viewModel.onTestCardSelected,
                onPayClick: { viewModel.onPayClick() },
                onPayPalApproved: { viewModel.onPayPalApproved() },
                onPayPalCancelled: viewModel.onPayPalCancelled
            )
            .navigationBarBackButtonHidden(state.isPaying) // ≈ TextButton(enabled = !isPaying)
        case .receipt(let id):
            TransactionDetailRoute(viewModel: container.makeTransactionDetailViewModel(id: id), isReceipt: true,
                                   onNewSale: { path = [] }) // ≈ popBackStack(ROUTE_SCANNER)
                .navigationBarBackButtonHidden()
        case .activity:
            ActivityScreen(viewModel: container.makeActivityViewModel(),
                           onTransactionClick: { path.append(.detail(id: $0)) })
        case .detail(let id):
            TransactionDetailRoute(viewModel: container.makeTransactionDetailViewModel(id: id), isReceipt: false, onNewSale: {})
        case .syncLab:
            SyncLabScreen(viewModel: container.makeSyncLabViewModel())
        }
    }
}

