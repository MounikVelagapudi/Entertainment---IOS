import SwiftUI

/// The Home screen ≈ `@Composable fun HomeScreenContent(homeViewModel, onNavigateToDetailScreen)`.
/// The View in MVVM: it reads `viewModel` state and sends events; no logic of its own.
struct HomeScreenContent: View {
    let viewModel: HomeViewModel
    let onNavigateToDetailScreen: @MainActor (Int, MediaSource) -> Void
    
    /// **`scenePhase`** = is the app in the foreground? ≈ the lifecycle that `repeatOnLifecycle(STARTED)` watches.
    @Environment(\.scenePhase) private var scenePhase
    
    var body: some View {
        // Card taps navigate; everything else goes to the view model ≈ the `onEvent` lambda in HomeScreenContent.kt.
        let onEvent: @MainActor (MediaUiEvents) -> Void = { event in
            if case .onTapOfMovieCard(let media) = event {
                onNavigateToDetailScreen(media.id, media.mediaSource)
            } else {
                viewModel.onEvent(event)
            }
        }
        let state = viewModel.uiState
        
        ScrollView { // ≈ Column(Modifier.verticalScroll(...))
            VStack(alignment: .leading, spacing: 16) {
                MediaSectionScreen(title: "Trending this week", state: state.tmdbUiState, isTappable: true,
                                   onEvent: onEvent, onScrollToEnd: { onEvent(.onScrolledToEnd(.trending)) })
                MediaSectionScreen(title: "Popular", state: state.popularMovieUiState, isTappable: true,
                                   onEvent: onEvent, onScrollToEnd: { onEvent(.onScrolledToEnd(.popular)) })
                MediaSectionScreen(title: "Top Rated", state: state.topRatedMoviesUiState, isTappable: true,
                                   onEvent: onEvent, onScrollToEnd: { onEvent(.onScrolledToEnd(.topRated)) })
            }
            .padding(.vertical)
        }
        .accessibilityIdentifier("home_screen")
        .task { await viewModel.observe() }          // collect state while visible
        .task { await viewModel.runPeriodicSync() }  // ≈ DisposableEffect { startHomeSync(); onDispose { cancelHomeSync() } }
        .onAppear { viewModel.onScreenEntered() }    // first show + every tab return
        .onChange(of: scenePhase) { _, phase in      // app back to the foreground
            if phase == .active { viewModel.onScreenEntered() }
        }
        // Info sheet while `disclosures` is set ≈ `GenericBottomSheet(item = disclosuresData, onDismiss = ...)`.
        // **`.sheet(item:)`** shows a modal sheet ≈ `ModalBottomSheet`; **`presentationDetents`** = its heights.
        .sheet(item: Binding(get: { viewModel.disclosures }, set: { if $0 == nil { viewModel.dismissInfoSheet() } })) { media in
            MediaDetailBottomSheetContent(media: media)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        // 🎲 ≈ an `IconButton` in the TopAppBar's `actions = { }`.
        .toolbar {
            Button("Surprise me", systemImage: "dice") { onEvent(.onTapOfSurpriseMe) }
        }
        // ViewModel-driven navigation ≈ `LaunchedEffect(navEvent) { navEvent?.let { navigate(it); vm.onNavigated(it.id) } }`.
        // **`.onChange(of:initial:)`** runs when the value changes; `initial: true` also runs it once on appear, so an
        // event that arrived while this screen was hidden is still handled when it comes back.
        .onChange(of: viewModel.navigation, initial: true) { _, event in
            guard let event else { return }                       // **`guard let`** ≈ `val e = event ?: return`
            viewModel.onEvent(.onNavigationHandled(id: event.id))  // consume FIRST so it can't run twice
            switch event.value {
            case .detail(let id, let source): onNavigateToDetailScreen(id, source)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = viewModel.toast {
                ToastView(toast: toast) { viewModel.onEvent(.onToastShown(id: toast.id)) }
            }
        }
    }
}

/// One section: spinner, row, or error text ≈ `@Composable fun MediaSectionScreen(title, state, ...)`.
struct MediaSectionScreen: View {
    let title: String
    let state: MediaSectionUiState
    let isTappable: Bool
    let onEvent: @MainActor (MediaUiEvents) -> Void
    var onScrollToEnd: @MainActor () -> Void = {}
    
    var body: some View {
        switch state {
        case .loading:
            ProgressView() // ≈ CircularProgressIndicator
                .padding(.horizontal)
                .accessibilityLabel("Loading \(title)")
        case .success(let data):
            MediaCardComponentUI(title: title, uiModel: data, isTappable: isTappable, onEvent: onEvent, onScrollToEnd: onScrollToEnd)
                .transition(.opacity) // ≈ Modifier.fadeInOnLoad()
        case .error(let message):
            Text(message).padding(.horizontal)
        }
    }
}

/// A short message at the bottom that hides itself ≈ Android's `Toast.makeText(..., LENGTH_SHORT)`.
/// iOS has no built-in toast, so this is a small capsule shown for 2 seconds.
struct ToastView: View {
    let toast: OneTimeEvent<String>
    let onShown: @MainActor () -> Void
    
    var body: some View {
        Text(toast.value)
            .font(.callout)
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.black.opacity(0.8), in: Capsule())
            .padding(.bottom, 24)
        // Keyed by the event's id, not its text: the SAME message tapped twice still restarts the 2 s timer
        // ≈ `LaunchedEffect(toast.id)`. (Keyed by text, the 2nd toast vanished early: the timer didn't restart.)
            .task(id: toast.id) {
                AccessibilityNotification.Announcement(toast.value).post() // VoiceOver reads it, like TalkBack reads a Toast
                try? await Task.sleep(for: .seconds(2))
                onShown()
            }
    }
}

#Preview("Section states") {
    VStack(alignment: .leading, spacing: 16) {
        MediaSectionScreen(title: "Trending this week", state: .loading, isTappable: false, onEvent: { _ in })
        MediaSectionScreen(title: "Popular", state: .success(PreviewConstants.previewMediaUiModel), isTappable: false, onEvent: { _ in })
        MediaSectionScreen(title: "Top Rated", state: .error("Something went wrong"), isTappable: false, onEvent: { _ in })
    }
}
