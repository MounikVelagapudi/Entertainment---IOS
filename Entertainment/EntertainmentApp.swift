import Home
import PaymentSDK // ≈ `import com.paymentsdk.api.*`
import SwiftUI

/// **`@main`** marks where the app starts ≈ the launcher `MainActivity` in `AndroidManifest.xml`.
/// **`App`** ≈ Android's `EntertainmentApplication` + `setContent { }` in `MainActivity`.
@main struct EntertainmentApp: App {

    /// Runs once at start-up ≈ `EntertainmentApplication.onCreate()`.
    init() {
        // Same call as Android: `PaymentSDK.initialize(this, PaymentSDKConfig("Entertainment Snacks", Sandbox, PUBLISHABLE_KEY))`.
        // (iOS needs no `Context`.) Must happen before the POS tab opens PaymentSDK checkout.
        // Publishable key only. The secret key belongs to the backend (`SandboxMerchantBackend` here).
        PaymentSDK.initialize(config: PaymentSDKConfig(
            merchantName: "Entertainment Snacks",
            environment: .sandbox,
            publishableKey: PaymentSDKSandbox.publishableKey
        ))
        // TMDB key for the Home tab ≈ Android's `BuildConfig.TMDB_API_KEY` (from keys.properties, not in git).
        // Here it lives in `Secrets.swift`, which is git-ignored too.
        HomeContainer.shared = HomeContainer(tmdbAPIKey: Secrets.tmdbAPIKey)
    }

    /// **`WindowGroup`** = the app's window ≈ the Activity's content.
    var body: some Scene {
        WindowGroup {
            MainTabsView()
        }
    }
}
