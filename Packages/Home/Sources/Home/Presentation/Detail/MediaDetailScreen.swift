import SwiftUI

/// Full-screen movie page ≈ `@Composable fun MediaDetailScreen(mediaId, mediaSource, onBackClick, ...)`.
/// The back button comes from the navigation bar (≈ the TopAppBar "BACK" button + `popBackStack()`).
struct MediaDetailScreen: View {
    let mediaId: Int
    let mediaSource: MediaSource?
    @State var viewModel: MediaDetailsViewModel
    /// ≈ `onReviewsClick` → `navController.navigate("$ROUTE_REVIEWS_BASE/$mediaId") { launchSingleTop = true }`.
    var onReviewsClick: @MainActor () -> Void = {}

    var body: some View {
        Group {
            switch viewModel.detailsUiState {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .success(let media):
                MediaDetailScreenUI(media: media)
            case .error:
                Text("ERROR").padding().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        // `.task(id:)` reruns when the id changes ≈ `LaunchedEffect(mediaId, mediaSource)`.
        // ≈ the TopAppBar `actions = { TextButton(onClick = onReviewsClick) { Text("Reviews") } }`.
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Reviews", action: onReviewsClick).accessibilityIdentifier("detail_reviews")
            }
        }
        .task(id: mediaId) { await viewModel.loadCachedData(id: mediaId, source: mediaSource) }
        #if os(iOS) // iOS-only modifiers; `#if os(...)` ≈ a source set that only builds for one platform
        .toolbar(.hidden, for: .tabBar) // full screen, like Android's detail route above the tabs
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

/// ≈ `@Composable fun MediaDetailScreenUI(modifier, media)`.
struct MediaDetailScreenUI: View {
    let media: MediaResults

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            PosterImage(path: media.imageUrl)
                .frame(maxWidth: .infinity, maxHeight: .infinity) // ≈ Modifier.weight(1f).fillMaxWidth()
                .clipped()
            Text(media.title).font(.system(size: 11)).lineLimit(1).padding(.horizontal, 2).padding(.top, 4)
            Text(media.releaseDate).font(.system(size: 8)).foregroundStyle(.blue).padding(.horizontal, 2)
        }
        .padding()
    }
}

#Preview {
    MediaDetailScreenUI(media: PreviewConstants.previewMovie)
}
