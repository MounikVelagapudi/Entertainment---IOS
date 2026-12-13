import SwiftUI

/// Reviews for a movie (TMDB page 1) ≈ `@Composable fun MovieReviewsScreen(movieId, onBackClick, viewModel)`.
struct MovieReviewsScreen: View {
    let movieId: Int
    @State var viewModel: MovieReviewsViewModel

    var body: some View {
        MovieReviewsContent(
            uiState: viewModel.uiState,
            aiTakeState: viewModel.aiTakeState,
            onRetryClick: { viewModel.retry() },
            onGenerateAiTake: { viewModel.generateAiTake() }
        )
        .navigationTitle("Reviews")
        .task(id: movieId) { await viewModel.load(movieId: movieId)?.value } // ≈ LaunchedEffect(movieId) { load(movieId) }
        #if os(iOS)
        .toolbar(.hidden, for: .tabBar)
        #endif
    }
}

/// Stateless content, easy to preview ≈ `@Composable fun MovieReviewsContent(...)`.
struct MovieReviewsContent: View {
    let uiState: MovieReviewsUiState
    let aiTakeState: AiTakeUiState
    let onRetryClick: @MainActor () -> Void
    let onGenerateAiTake: @MainActor () -> Void

    var body: some View {
        switch uiState {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .empty:
            Text("No reviews yet").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .error(let message):
            VStack(spacing: 8) {
                Text(message)
                Button("Retry", action: onRetryClick).buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .success(let reviews):
            ScrollView {
                LazyVStack(spacing: 12) { // ≈ LazyColumn(verticalArrangement = spacedBy(12.dp))
                    AiTakeCard(state: aiTakeState, onGenerateClick: onGenerateAiTake)
                    ForEach(reviews) { ReviewCard(review: $0) }
                }
                .padding(16)
            }
        }
    }
}

/// One review; tap to expand ≈ the private `ReviewCard` composable.
struct ReviewCard: View {
    static let collapsedMaxLines = 4

    let review: MovieReview
    /// ≈ `rememberSaveable(review.id) { mutableStateOf(false) }`.
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(review.author).font(.subheadline.bold()).lineLimit(1)
                Spacer()
                if let rating = review.rating {
                    Text(String(format: "%.1f/10", locale: Locale(identifier: "en_US_POSIX"), rating)).font(.caption)
                }
            }
            Text(String(review.createdAt.prefix(10))).font(.caption2) // ISO-8601; the date part is enough
            Text(review.content)
                .font(.callout)
                .lineLimit(expanded ? nil : Self.collapsedMaxLines) // nil = no limit ≈ Int.MAX_VALUE
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.gray.opacity(0.1), in: RoundedRectangle(cornerRadius: 12)) // ≈ Card
        .contentShape(Rectangle())
        .onTapGesture { withAnimation { expanded.toggle() } }
        .accessibilityElement(children: .combine)
        .accessibilityHint(expanded ? "Double-tap to collapse" : "Double-tap to read the full review")
        .accessibilityAddTraits(.isButton)
    }
}

let previewReviews = [
    MovieReview(id: "r1", author: "Jane Critic", rating: 8.0,
                content: "A tight, well-paced thriller with a final act that actually lands. The lead performance carries the slower middle stretch.",
                createdAt: "2024-05-12T10:15:30.000Z"),
    MovieReview(id: "r2", author: "moviebuff42", rating: nil,
                content: "Not for me. Pretty to look at, but the story never quite comes together.",
                createdAt: "2024-06-01T08:00:00.000Z"),
]

#Preview("Success") {
    MovieReviewsContent(uiState: .success(previewReviews), aiTakeState: .idle(reviewCount: 2), onRetryClick: {}, onGenerateAiTake: {})
}

#Preview("Error") {
    MovieReviewsContent(uiState: .error("No internet connection"), aiTakeState: .hidden, onRetryClick: {}, onGenerateAiTake: {})
}
