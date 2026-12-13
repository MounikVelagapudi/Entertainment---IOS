import Home // the Home tab package ≈ `implementation(project(":feature:tabs:tmdb:presentation"))`
import POS // the POS feature package ≈ `implementation(project(":feature:tabs:pos"))`
import SwiftUI

/// The bottom tabs ≈ Android's `enum class AppDestinations(label, icon)`.
/// Icons are **SF Symbols** (Apple's built-in icon set) ≈ the `R.drawable.ic_*` vector drawables.
enum AppDestinations: String, CaseIterable, Identifiable {
    case home, userCredentials, pos, watchlist, profile

    var id: Self { self }

    var label: String {
        switch self {
        case .home: "Home"
        case .userCredentials: "User Credentials"
        case .pos: "POS"
        case .watchlist: "WatchList"
        case .profile: "Profile"
        }
    }

    var icon: String {
        switch self {
        case .home: "house"                     // ic_home
        case .userCredentials: "heart"          // ic_favorite
        case .pos: "person.crop.square"         // ic_account_box
        case .watchlist: "bookmark"             // ic_bookmark
        case .profile: "person"                 // ic_person
        }
    }
}

/// ≈ Android's `MainTabsScreen` (NavigationSuiteScaffold + `when (currentDestination)`).
/// **`TabView(selection:)`** is the bottom bar; each `Tab` ≈ one `item(icon, label, selected, onClick)`.
struct MainTabsView: View {
    /// **`@SceneStorage`** survives the app being killed and restored ≈ `rememberSaveable`.
    @SceneStorage("currentDestination") private var currentDestination: AppDestinations = .home

    var body: some View {
        TabView(selection: $currentDestination) {
            ForEach(AppDestinations.allCases) { destination in
                Tab(destination.label, systemImage: destination.icon, value: destination) {
                    content(for: destination)
                }
            }
        }
    }

    @ViewBuilder
    private func content(for destination: AppDestinations) -> some View {
        switch destination {
        case .home:
            HomeScreen() // ≈ `AppDestinations.HOME -> HomeScreenContent(onNavigateToDetailScreen = ...)`
        case .pos:
            PosScreen() // ≈ `AppDestinations.POS -> PosScreen(modifier)`
        default:
            ComingSoonView(title: destination.label)
        }
    }
}

/// Stand-in for the tabs not ported yet (User Credentials, WatchList, Profile).
struct ComingSoonView: View {
    let title: String

    var body: some View {
        // **`ContentUnavailableView`** = Apple's standard empty-state screen ≈ a centred icon + text Column.
        ContentUnavailableView(title, systemImage: "hammer",
                               description: Text("Not ported to iOS yet. Home and POS are done; this one comes later."))
    }
}

#Preview {
    MainTabsView()
}
