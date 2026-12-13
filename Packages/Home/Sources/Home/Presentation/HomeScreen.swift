import SwiftUI

/// The Home tab's root: Home list → movie detail ≈ the `ROUTE_MAIN` → `ROUTE_SCREEN2/{id}?source=` routes in
/// Android's `MainActivity` NavHost. `public` because the app target shows it.
public struct HomeScreen: View {
    /// The screens above the list ≈ `"$ROUTE_SCREEN2_BASE/$id?$ARG_SOURCE=..."` and `"$ROUTE_REVIEWS_BASE/$id"`.
    enum Route: Hashable {
        case detail(id: Int, source: MediaSource?)
        case reviews(movieId: Int)
    }

    private let container: HomeContainer
    @State private var viewModel: HomeViewModel
    @State private var path: [Route] = []

    public init(container: HomeContainer = .shared) {
        self.container = container
        _viewModel = State(initialValue: container.makeHomeViewModel())
    }

    public var body: some View {
        NavigationStack(path: $path) {
            HomeScreenContent(viewModel: viewModel) { id, source in
                path.append(.detail(id: id, source: source)) // ≈ navController.navigate(...)
            }
            .navigationTitle("Home")
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .detail(let id, let source):
                    MediaDetailScreen(mediaId: id, mediaSource: source, viewModel: container.makeMediaDetailsViewModel()) {
                        // ≈ `launchSingleTop = true`: don't stack the same reviews screen twice.
                        if path.last != .reviews(movieId: id) { path.append(.reviews(movieId: id)) }
                    }
                case .reviews(let movieId):
                    MovieReviewsScreen(movieId: movieId, viewModel: container.makeMovieReviewsViewModel())
                }
            }
        }
    }
}
