# Entertainment-iOS

iOS port of the Android **Entertainment** app (`~/AndroidStudioProjects/NEW`), built to consume the in-house
**PaymentSDK** (`github.com/MounikVelagapudi/PaymentSDK-IOS`, version **2.0.0**). The **Home** tab (with detail + Reviews + AI Take) and **POS** are ported; the other tabs are
placeholders.

## 1. Running it

| What | How |
|---|---|
| Open in Xcode | `open Entertainment.xcodeproj`, scheme **Entertainment**, run on **iPhone 18 Pro** |
| Build from the terminal | `xcodebuild -project Entertainment.xcodeproj -scheme Entertainment -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build` |
| POS tests (160) | `cd Packages/POS && swift test` |
| Home tests (133) | `cd Packages/Home && swift test` |
| Real on-device AI Take test | `cd Packages/Home && HOME_ON_DEVICE_AI=1 swift test --filter FoundationModelsTextGeneratorTests` (needs macOS 26 with Apple Intelligence on) |
| TMDB key (Home tab) | `cp Secrets.swift.example Entertainment/Secrets.swift`, paste your key. The file is git-ignored ≈ Android's `keys.properties` |

POS needs no server: its backend is mocked inside the app (same as Android), and PaymentSDK runs in **sandbox**.
Home calls the real TMDB API; without a key it shows "TMDB API key missing" in each section.

## 2. Project layout (Android ↔ iOS)

```
Entertainment-iOS/
├── Entertainment.xcodeproj        ← the app project          ≈ :app module
├── Entertainment/                 ← app target
│   ├── EntertainmentApp.swift     ← PaymentSDK.initialize + TMDB key ≈ EntertainmentApplication.onCreate()
│   ├── MainTabsView.swift         ← 5 bottom tabs            ≈ MainActivity.MainTabsScreen + AppDestinations
│   └── Secrets.swift              ← TMDB key, NOT in git     ≈ keys.properties
├── Packages/Home/                 ← Home tab ≈ :feature:tabs:tmdb:{trending,popular,toprated,presentation} + :core
│   └── Sources/Home/{Core, Trending, Popular, TopRated, Presentation, DI}
└── Packages/POS/                  ← POS feature, a local Swift Package ≈ :feature:tabs:pos
    ├── Package.swift              ← depends on PaymentSDK-IOS from GitHub, from: "2.0.0"
    ├── Sources/POS/{Domain, Data, Presentation, DI, Util}
    └── Tests/POSTests/
```

**How the SDK is imported:** from **GitHub by version**, both by the app (to call `PaymentSDK.initialize`) and by the
POS package (to open checkout): `https://github.com/MounikVelagapudi/PaymentSDK-IOS`, **Up to Next Major** from
**2.0.0** (any 2.x.x, never a breaking 3.0.0). ≈ Android's `implementation("com.paymentsdk:paymentsdk:...")`.

- The exact version is pinned in `Entertainment.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`
  (committed, ≈ a Gradle lock file). Update it with **File → Packages → Update to Latest Package Versions**.
- The package is referenced by its **identity**, the last part of the URL: `PaymentSDK-IOS`.
- **Developing the SDK and the app together?** Temporarily point both at the folder instead
  (`.package(path: "../../../PaymentSDK-iOS")` in `Packages/POS/Package.swift`, and the project's package), then
  switch back before committing.

## 2b. Home tab (Trending / Popular / Top Rated)

### Clean architecture + MVVM

```
 View (SwiftUI)            HomeScreenContent, MediaCardComponentUI, MediaDetailScreen     ← draws state, sends MediaUiEvents
   │  reads uiState / sends events
 ViewModel (@Observable)   HomeViewModel, MediaDetailsViewModel                           ← no SwiftUI types, no URLSession
   │  calls
 Domain (plain Swift)      TrendingUseCase, PopularMovieUseCase, TopRatedUseCase,
                           *Repo protocols, *Movie models, AppResult, AppError, Resource ← depends on nothing
   ▲  implements
 Data                      *RepoImpl, *DataMapper, OfflineFirstCache, MovieCacheDao (SwiftData),
                           HomeScreenAPI (URLSession), SafeNetwork, DTOs                 ← the only layer that knows TMDB/SwiftData
 DI                        HomeContainer                                                  ← wires concrete types (≈ Hilt modules)
```

Arrows point inward: Presentation → Domain ← Data, exactly like Android. Views only see UI models (`MediaResults`),
never DTOs or SwiftData objects.

**MVVM on iOS** is the same idea as on Android: the view model owns state (`private(set) var uiState`, ≈ a `StateFlow`),
the view reads it and sends events (`viewModel.onEvent(.onTapOfDisclosure(movie))`, ≈ `onEvent(MediaUiEvents...)`).
`@Observable` replaces `StateFlow` + `collectAsStateWithLifecycle()`.

### File mapping

| Android | iOS | Notes |
|---|---|---|
| `core/domain/Result.kt`, `AppError.kt`, `Resource.kt`, `Mapper.kt` | `Core/Domain/AppResult.swift`, `AppError.swift` | `Result` → `AppResult` (Swift already has a `Result`); sealed interfaces → enums |
| `core/home/MediaItem.kt` | `Core/Domain/MediaItem.swift` | interfaces → protocols |
| `core/data/networking/SafeNetwork.kt`, `ErrorResponse.kt` | `Core/Data/Networking/SafeNetwork.swift` | same retry (2 × 400 ms) and error table; `URLError` codes replace Java exceptions |
| `core/home/HomeScreenApi.kt` + DTOs | `HomeScreenAPI.swift`, `MovieDTOs.swift` | Retrofit → `URLSession`; one DTO for the three identical lists |
| `OfflineFirstCache`, `StorageHealthMonitor` | `Core/Data/Local/…` | same "cache first, RAM fallback" logic |
| Room `trending_movies` / `popular_movies` / `top_rated_movies` + 3 DAOs | one SwiftData `MovieEntity` table with a `list` column + `MovieCacheDao` | SwiftData predicates need concrete types, so one table avoids three copies of every query |
| `:trending`, `:popular`, `:toprated` (domain + data) | `Trending/`, `Popular/`, `TopRated/`, each with `Domain/` and `Data/{Mapper, Repository}` | same repos and use cases; Domain models trimmed (see below) |
| `HomeViewModel`, `HomeCombinedUiState`, `MediaSectionUiState` | `Presentation/Home/…` | same paging, in-flight guards, 5-minute staleness |
| `HomeSyncWorker` (WorkManager, every 15 min) | `HomeSyncWorker` + `runPeriodicSync()` | runs every 15 min **while the Home tab is visible** |
| `HomeScreenContent`, `MediaCardComponentUI`, `GenericBottomSheet` | `HomeScreenContent.swift`, `MediaCardComponentUI.swift` | `ModalBottomSheet` → `.sheet` + detents; Toast → a small capsule overlay |
| `MediaDetailScreen` + `MediaDetailsViewModel` | `Presentation/Detail/…` | read from the cache by id, like Android; "Reviews" button in the toolbar |
| `:reviews` `ReviewsApi`, `ReviewsDTO`, `ReviewsDataMapper`, `ReviewsRepoImpl` | `Reviews/Data/ReviewsRepoImpl.swift` | not cached, page 1 only (same as Android) |
| `:reviews` domain: `MovieReview`, `ReviewsRepo`, `GetMovieReviewsUseCase` | `Reviews/Domain/MovieReview.swift` | `operator fun invoke` → `callAsFunction` |
| `domain/aitake/*`: `AiTake`, `AiTakeParser`, `AiTakePromptBuilder`, `ReviewTrimmer`, `GetAiTakeUseCase` | `Reviews/Domain/AiTake/AiTake.swift` | same prompt, budget (8 reviews, 8,000 chars) and labels |
| `MovieReviewsViewModel`, `MovieReviewsScreen`, `AiTakeCard` | `Reviews/Presentation/…` | same states and texts |
| `core/ai` `AiTextGenerator` (domain) | `Core/AI/AiTextGenerator.swift` | protocol; the use case only knows this |
| `core/ai` `FirebaseAiTextGenerator` (Gemini, cloud) | `Core/AI/FoundationModelsTextGenerator.swift` | **Apple's on-device model** instead; label shows "On-device" |
| `NetworkModule`'s shared `Retrofit` | `TMDBClient` in `HomeScreenAPI.swift` | one place that adds `api_key` and decodes; Home and Reviews APIs both use it |

### Data mappers

Every place data changes shape has its own mapper, in each feature's `Data/Mapper/` folder:

```
TMDB JSON (DTO) ──<Feature>DataMapper──▶ Domain model ──<Feature>RecordMapper──▶ database row (MovieRecord)
                                              │          ◀──────────────────────  (reading the cache back)
                                              └──toMediaUiModel──▶ UI model  (Presentation)
```

| Feature | DTO → Domain | Domain ⇄ DB row | Repository |
|---|---|---|---|
| Trending | `Trending/Data/Mapper/TrendingDataMapper` | `TrendingRecordMapper` | `Trending/Data/Repository/TrendingRepoImpl` |
| Popular | `Popular/Data/Mapper/PopularMovieDataMapper` | `PopularRecordMapper` | `Popular/Data/Repository/PopularMoviesRepoImpl` |
| Top Rated | `TopRated/Data/Mapper/TopRatedDataMapper` | `TopRatedRecordMapper` | `TopRated/Data/Repository/TopRatedRepoImpl` |
| Reviews | `Reviews/Data/Mapper/ReviewsDataMapper` | (not cached) | `Reviews/Data/Repository/ReviewsRepoImpl` (+ `Remote/ReviewsAPI`, `Remote/ReviewsDTO`) |

The `Mapper` / `RecordMapper` protocols live in `Core/Data/Mapper/` (Data, not Domain: only Data knows DTOs and rows).
**Domain models only carry what the app shows**: `id`, `title`, `posterPath`, `releaseDate`, `voteAverage`, plus
`overview` for Trending and Popular. The DTOs still decode everything TMDB sends; the mapper drops the rest.

### Differences from Android (on purpose)

| Topic | Android | iOS | Why |
|---|---|---|---|
| Background refresh | WorkManager periodic work, even with the app closed | refresh every 15 min while Home is visible, plus on every return after 5 min | iOS background refresh (`BGAppRefreshTask`) runs only when iOS decides |
| Corrupt database | recreate Room once, then RAM fallback | straight to RAM fallback | SwiftData has no "corrupt file" error type to detect |
| Storage | 3 Room tables | 1 SwiftData table + `list` column | see above |
| AI Take model | Firebase AI → Gemini in the cloud | Apple **Foundation Models**, on the device | no third-party SDK, no cost, reviews never leave the phone. Needs iOS 26 + an Apple Intelligence device; otherwise the card says "AI summaries aren't available right now." |
| AI Take parser | sections end at the first position of each label | sections end at the *next* label anywhere | the smaller on-device model sometimes wrote one take per review; the prompt also asks for "one combined take" |
| Reviews top bar | "BACK" text button | system back chevron | iOS convention |
| OMDb slot in `HomeCombinedUiState` | present but never used | left out | dead code |
| Domain models / cache columns | copy ~15 TMDB fields | only the 6 the app shows | "send only what Domain needs"; the DTO keeps the full JSON. The store is now `home_movies_v2` (a fresh cache file instead of a migration) |

Kept on purpose, to match Android: only **Popular** passes its overview to the info sheet (Trending/Top Rated show
"No description available."), and error text is the error's name (e.g. `NoInternetError`).

## 3. POS: file-by-file mapping

| Android (Kotlin) | iOS (Swift) | Notes |
|---|---|---|
| `domain/model/PosModels.kt`, `Payment.kt` | `Domain/Model/PosModels.swift`, `Payment.swift` | `data class` → `struct`, `sealed interface` → `enum` with associated values |
| `domain/PosRepository.kt`, `PaymentProcessor.kt`, `BarcodeScanner.kt`, `NetworkMonitor.kt` | `Domain/*.swift` | `interface` → `protocol`; `Flow<T>` → `AsyncStream<T>` |
| `domain/ProductCatalog.kt`, `ConflictResolver.kt` | same names | same 6 products, same refund-then-void rule |
| Room `TransactionEntity` / `LineEntity` / `EventEntity` | `Data/Local/TransactionEntities.swift` | **SwiftData** `@Model` classes |
| Room `TransactionDao` | `Data/Local/TransactionDao.swift` | a **`@ModelActor`** (one thread, like Room's query executor) |
| `OfflineFirstPosRepository` | `Data/OfflineFirstPosRepository.swift` | "row first, charge second"; observers re-query on every DB change |
| `PosApi` (Retrofit) + DTOs | `Data/Remote/PosAPI.swift` | `URLSession` + `Codable` |
| `MockBackend`, `MockPosInterceptor` | `Data/Remote/MockBackend.swift`, `MockPosServer.swift` | interceptor → **`URLProtocol`**; same endpoints, codes, defaults (800 ms, 20 %, 1 hot dog) |
| `PosSyncWorker` (WorkManager) | `Data/Sync/PosSyncWorker.swift` | same per-sale logic, event names, max 5 attempts |
| `PosSyncScheduler` (WorkManager) | `Data/Sync/PosSyncScheduler.swift` | in-app **actor** queue: waits for network, exponential backoff 10 s, appends to one chain |
| `SimulatedPaymentProcessor` | `Data/Payment/SimulatedPaymentProcessor.swift` | same 5 methods; PaymentSDK refunds still unsupported |
| `domain/MerchantBackend.kt` | `Domain/MerchantBackend.swift` | `createPaymentSession` / `paymentStatus`; `ServerPaymentStatus` → `enum` `.paid` / `.notPaid` |
| `SandboxMerchantBackend` | `Data/Payment/SandboxMerchantBackend.swift` | an **`actor`**; the only place with the secret key |
| `SimulatedBarcodeScanner` + `ScanSimulatorSettings` | `Data/Scanner/SimulatedBarcodeScanner.swift` | 700 ms aim, 10 % unknown `000000000000` |
| `AndroidNetworkMonitor` | `Data/Network/SystemNetworkMonitor.swift` | **`NWPathMonitor`** + a "Simulate offline" switch |
| `di/PosModule.kt` (Hilt) | `DI/PosContainer.swift` | hand-written singletons + view-model factories |
| `PosViewModel`, `ActivityViewModel`, `TransactionDetailViewModel`, `SyncLabViewModel` | same names | `@MainActor @Observable`; actions return their `Task` for tests |
| `PosScreen` (NavHost) | `Presentation/PosScreen.swift` | **`NavigationStack(path:)`** with a `PosRoute` enum |
| `ScannerScreen`, `CheckoutScreen`, `TransactionDetailScreen`, `ActivityScreen`, `SyncLabScreen`, `PosComponents` | same names | same texts, hints, chips, colours by status |
| `PaymentSdkResults.kt` | `Presentation/PaymentSdkResults.swift` | same messages |

## 4. PaymentSDK in the POS (same flow as Android, SDK 1.5.0 payment intents)

| Step | What happens |
|---|---|
| 1 | Cashier picks **PaymentSDK** and taps Pay → `createDraft(PAYMENT_SDK)` saves an **AWAITING_PAYMENT** row first |
| 2 | `MerchantBackend.createPaymentSession(saleId, lines)` ("our own server") prices the cart from **its own** price list and creates a payment intent with the **secret key**. Only barcodes + quantities are sent, never prices |
| 2b | Server amount ≠ draft total → draft discarded, "Prices changed, please rescan". Backend down → draft discarded, "Couldn't reach the server, try again" |
| 3 | `uiState.sdkCheckout = SdkCheckoutRequest(saleId, clientSecret)` → `PosScreen` binds it to **`.paymentSDKCheckout(request:onResult:)`** with `PaymentRequest.forPaymentIntent(clientSecret:)`. The SDK's sheet loads the amount from the payment server and takes the card (the POS never sees card data) |
| 4 | On the result, the POS **asks its backend** `paymentStatus(saleId)`, it doesn't trust the SDK alone |
| 4a | **`.paid`** → `completePayment` (PENDING, the **server's** transaction id + last 4), plus `CREDITS_EARNED` "Customer earned N credits" if the SDK reported credits → receipt. Also when the SDK said cancelled (the money was taken) |
| 4b | **`.notPaid`** + SDK success → draft **kept**, "Payment not confirmed by the server. Check Activity." |
| 4c | **`.notPaid`** + Cancelled / Failed → draft discarded, cart kept ("Customer cancelled PaymentSDK checkout" / "PaymentSDK: …") |
| 4d | Backend or DB error → draft kept, "Couldn't confirm the payment. Check Activity." |
| 5 | The sync worker posts the sale like any other |

`PaymentResult.success(... orderId)` lets the POS finish the right sale even if the app was killed while checkout was open.
The app holds only the **publishable key** (`PaymentSDKConfig(..., publishableKey: PaymentSDKSandbox.publishableKey)` in
`EntertainmentApp.swift`). `SandboxMerchantBackend` plays the server with `PaymentSDKSandbox` and the secret key; on a
real backend that key lives in the server's environment.

## 5. Differences from Android (on purpose)

| Topic | Android | iOS | Why |
|---|---|---|---|
| Background sync | WorkManager (survives app kill) | in-app queue while the app runs + resync on tab open | iOS `BGTaskScheduler` runs whenever iOS decides (minutes–hours), useless for a demo; the resync-on-open safety net is the same as Android's |
| Going offline | airplane mode | airplane mode on a device, **"Simulate offline"** in Sync Lab | the Simulator shares the Mac's network |
| SDK sheet open | `onSdkCheckoutLaunched()` clears the request at launch | `onSdkCheckoutFinished()` clears it when the sheet closes | on iOS the sheet stays open while the binding is set |
| Camera scanner | CameraX + ML Kit (not wired) | VisionKit `DataScannerViewController` (not wired) | both use the simulator |

## 6. Testing

See **TESTING.md** for the test layout (it mirrors the source folders) and an Android → iOS testing cheat sheet.

**Reviews + AI Take: 44 tests** (in `HomeTests`): `ReviewsDataMapperTests`, `ReviewsRepoImplTests`, `AiTakeParserTests`,
`AiTakePromptBuilderTests`, `ReviewTrimmerTests`, `GetAiTakeUseCaseTests`, `MovieReviewsViewModelTests` (≈ Android's
`MovieReviewsViewModelTest` + `MovieReviewsViewModelAiTakeTest`). The model is faked (`FakeAiTextGenerator`); one opt-in
test runs the real on-device model.

**Home list + detail: 56 tests** (`HomeTests`): `SafeNetworkTests` (error table, retries), `MapperTests`, `FormatterTests`,
`RepoTests` (≈ `TopRatedRepoImplTest` + `PopularMoviesRepoImplTest`: cache writes, offline-first, RAM fallback, paging
sortOrder), `UseCaseTests` (≈ `TrendingUseCaseTest` / `TopRatedUseCaseTest`), `HomeViewModelTests` (≈ `HomeViewModelTest`
+ paging, staleness, periodic sync), `MediaDetailsViewModelTests`. The TMDB API is faked; the cache is real in-memory SwiftData.

**POS:** 167 tests in **Swift Testing**, mirroring the Android test classes (names copied where they apply):
`ProductCatalogTests`, `PosModelsTests`, `MockBackendTests`, `MockPosServerTests`, `OfflineFirstPosRepositoryTests`,
`PosSyncWorkerTests`, `PosSyncSchedulerTests`, `SimulatedPaymentProcessorTests`, `ConflictResolverTests`,
`PaymentSdkResultsTests`, `SandboxMerchantBackendTests`, `SimulatedBarcodeScannerTests`, `PosViewModelTests` (including the 9 PaymentSDK tests, with a `FakeMerchantBackend`),
`ActivityViewModelTests`, `TransactionDetailViewModelTests`, `SyncLabViewModelTests`.
They use an in-memory SwiftData database and the real mock server over `URLSession`, each under its own host so tests run in parallel.

## 7. iOS keywords for Android developers (new in this project)

| iOS | In one sentence | Android equivalent |
|---|---|---|
| **SwiftData** | Apple's database framework built on SQLite | **Room** |
| **`@Model`** | marks a class as a database table | `@Entity` |
| **`@Attribute(.unique)`** | no two rows share this value | `@PrimaryKey` |
| **`@Relationship(deleteRule: .cascade)`** | deleting a parent deletes its children | `@ForeignKey(onDelete = CASCADE)` |
| **`ModelContainer`** | the database instance | `RoomDatabase` |
| **`ModelContext`** / **`save()`** | a unit of work; `save()` commits it | a Room `@Transaction` |
| **`@ModelActor`** | an actor with its own `ModelContext` | a DAO that runs on one background thread |
| **`#Predicate`** / **`FetchDescriptor`** | a type-checked WHERE clause / the whole query with sort | `@Query("... WHERE ...")` |
| **`AsyncStream`** | a stream of values you read with `for await` | `Flow` / `Channel` |
| **`AsyncStream.makeStream`** + **`continuation`** | a stream plus its "emit" handle | `callbackFlow { trySend() }` |
| **`onTermination`** | runs when the reader stops | `awaitClose { }` |
| **`StateStream`** (ours) | current value + change stream | `MutableStateFlow` |
| **`OSAllocatedUnfairLock`** | a fast lock around some state | `Mutex` / `synchronized` |
| **`withTaskGroup`** | run several child tasks, wait for all | `coroutineScope { launch {} ; launch {} }` |
| **`Task`** (returned from an action) | a handle to started async work | `Job` from `launch` |
| **`.task { }`** | async work tied to a view's lifetime | `LaunchedEffect(Unit)` / `collectAsStateWithLifecycle` |
| **`NWPathMonitor`** | reports network changes | `ConnectivityManager.NetworkCallback` |
| **`URLProtocol`** | answers `URLSession` requests itself | OkHttp `Interceptor` that doesn't call `proceed()` |
| **`BGTaskScheduler`** | background work iOS runs when it chooses | WorkManager (but far less predictable) |
| **`NavigationStack(path:)`** | a screen stack driven by an array | `NavHost` + `NavController` back stack |
| **`.navigationDestination(for:)`** | which screen to show for a route value | the `composable(route) { }` table |
| **`TabView`** / **`Tab`** | bottom tab bar / one tab | `NavigationSuiteScaffold` / `item(...)` |
| **SF Symbols** | Apple's built-in icon set, by name | `R.drawable.ic_*` vectors |
| **`@SceneStorage`** | view state that survives the app being killed | `rememberSaveable` |
| **`ContentUnavailableView`** | standard empty-state screen | a centred icon + text `Column` |
| **`Layout`** protocol | write your own layout | custom `Layout { measurables, constraints -> }` (we built `FlowRow`) |
| **`GeometryReader`** | gives a view its size | `BoxWithConstraints` |
| **`.alert(isPresented:)`** | a system alert while a flag is true | `AlertDialog` |
| **`List`** | a scrolling list with rows and dividers | `LazyColumn` |
| **`.accessibilityIdentifier`** | an id for UI tests | `Modifier.testTag` |
| **`.accessibilityAddTraits(.isSelected)`** | VoiceOver says "selected" | `Modifier.selectable(selected)` |
| **Module selector `PaymentSDK::PaymentResult`** | picks a type from one module when two share a name | `import ... as SdkPaymentResult` |
| **`@testable import`** | tests can see `internal` code | tests in the same Gradle module |
| **`#require`** | unwrap or fail the test now | `checkNotNull` / `assertNotNull` |
| **`#expect(throws:)`** | the code must throw this error | `assertThrows<...> { }` |
| **`` func `name with spaces`() ``** | test names written as sentences (raw identifiers) | Kotlin's backtick test names |
| **`defer { }`** | runs when the block ends, however it ends | `finally { }` |
| **`compactMap`** | map and drop `nil`s | `mapNotNull` |
| **`async let`** | start a child task now, `await` its result later | `val x = async { }` … `x.await()` |
| **`WritableKeyPath`** (`\.tmdbUiState`) | a reference to a property you can read/write | `HomeCombinedUiState::tmdbUiState` |
| **`AsyncImage`** | built-in image download + display | Coil's `AsyncImage` |
| **`LazyHStack`** in a horizontal `ScrollView` | a lazily built horizontal list | `LazyRow` |
| **`.onAppear`** on the last row | "scrolled to the end" | `derivedStateOf { lastVisibleIndex >= total - 1 }` |
| **`.sheet(item:)`** + **`presentationDetents`** | a modal sheet while a value is set, and its heights | `ModalBottomSheet` / `GenericBottomSheet` |
| **`scenePhase`** | is the app active / in the background | `Lifecycle.State` / `repeatOnLifecycle(STARTED)` |
| **`.toolbar(.hidden, for: .tabBar)`** | hide the bottom tabs on this screen | a full-screen route above `NavigationSuiteScaffold` |
| **`#if os(iOS)`** | code compiled only for iOS | a platform-specific source set |
| **`associatedtype`** | a protocol's own generic type | `Mapper<I, O>`'s type parameters |
| **`CodingKeys`** | map JSON `snake_case` names to Swift names | `@SerialName("poster_path")` |
| **`extension … where`** | add code only when a condition on the type holds | an extension on `Result<D : Comparable>` |
| **Regex literal `/[^a-z0-9]+/`** | a compiled regular expression | `Regex("[^a-z0-9]+")` |
| **`AccessibilityNotification.Announcement`** | make VoiceOver say something now | TalkBack reading a Toast |
| **Foundation Models** | Apple's built-in on-device LLM (iOS 26+) | Gemini Nano via ML Kit GenAI (on-device), or Firebase AI (cloud) |
| **`LanguageModelSession`** + **`streamResponse`** | a chat with the model; streams the reply as it is written | `generativeModel.generateContentStream(...)` |
| **`GenerationOptions`** | temperature, top-k, max tokens | `generationConfig { temperature = … }` |
| **`#available(iOS 26, *)`** | run this only on new-enough OS versions | `if (Build.VERSION.SDK_INT >= …)` |
| **`@available(iOS 26, *)`** | this function/type exists only on those versions | `@RequiresApi(…)` |
| **`callAsFunction`** | call an object like a function: `useCase(42)` | `operator fun invoke` |
| **`@Sendable` closure** | a closure that may run on any thread | a lambda passed to `withContext(Dispatchers.IO)`; Swift 6 traps if a main-actor-only closure runs elsewhere |
| **`@ViewBuilder`** | a property/function that returns different views per branch | a `when` inside a `@Composable` |
| **`Text + Text`** | join texts that keep their own styles | `buildAnnotatedString { withStyle(...) }` |
| **nested function** | a `func` inside a `func` | Kotlin local `fun` |
| **`URLError(.cancelled)`** vs **`CancellationError`** | URLSession's and Swift's ways of saying "cancelled"; treat both as "not an error" | `CancellationException` (always rethrow) |
| **`OSAllocatedUnfairLock`** | a small, fast lock | `Mutex` / `synchronized` |
| **`CustomStringConvertible`** + **`CustomReflectable`** | control what `print`/`"\(x)"` and `dump()` show; used to hide the client secret | overriding `toString()` |

## 8. Progress log

| Step | What we did | Why |
|---|---|---|
| 1 | Read the Android POS module (domain, data, presentation, tests, app shell) | same names, texts and behaviour |
| 2 | Domain layer | plain Swift, no UI or networking |
| 3 | Data layer: SwiftData DAO, repository, mock server, sync worker + scheduler, payments, scanner, network | offline-first exactly like Android |
| 4 | Presentation: 4 view models + 6 screens + navigation; PaymentSDK checkout wired in | the full scan → checkout → receipt flow |
| 5 | 151 tests, all passing (3 runs in a row) | mirrors the Android test classes |
| 6 | Xcode app with 5 tabs; POS tab live, others placeholders; SDK initialised at start-up | same shell as Android `MainTabsScreen` |
| 7 | Checked on the iPhone 18 Pro Simulator: card sale → receipt flips to SYNCED live; PaymentSDK sheet opens with "Entertainment Snacks" | it works in the real app, not only in tests |

| 8 | **Home tab**: read Android Home (trending / popular / top rated modules, core, HomeViewModel, detail) | same behaviour |
| 9 | Core (AppResult, AppError, SafeNetwork, offline-first cache) → 3 feature slices → MVVM presentation → DI | clean architecture, layer by layer |
| 10 | 56 Home tests, all passing (3 runs) | mirrors the Android test classes |
| 11 | Simulator check: without a key, each section shows the 401 "TMDB API key missing" error; with canned data, three rows of posters, titles, dates, ratings and info icons | it works in the real app |

| 12 | **Reviews + AI Take**: read Android `:reviews` and `core/ai`; ported domain → data → presentation, "Reviews" button on the detail screen | same flow as Android |
| 13 | Replaced Firebase AI with Apple's on-device **Foundation Models** behind the same `AiTextGenerator` protocol | no third-party SDK; only the Data layer changed |
| 14 | 44 new tests (100 in Home), 3 runs; the real on-device model produced a correct take on the Mac; Simulator shows the reviews list and AI Take card | the Simulator can't run the model (`ModelManagerError 1026`), so it shows "AI summaries aren't available right now." |

| 15 | **Cancellation fix**: `URLError(.cancelled)` (what URLSession throws) and `CancellationError` now both become `NetworkFailure.cancelled`; repos don't store it and the Reviews screen ignores it | before, leaving a screen mid-load could leave "IOFailure"/"UnknownFailure" behind as the section's error |
| 16 | **Flaky test crash fixed**: Core Data crashed (~1 run in 15) when parallel tests created databases at the same moment; `HomeDatabase.make` now creates them one at a time | 0 crashes in 40 runs after the fix; the app opens one database, so users never hit it |

| 17 | **Data mappers**: every feature has `Data/Mapper/` (DTO → Domain + Domain ⇄ DB row) and `Data/Repository/`; Domain models and cache columns trimmed to what the app shows; `Mapper` protocol moved from Domain to Data | same idea as MoviesLearn; 109 tests pass |

| 18 | **Unit tests reorganised + completed**: test folders mirror the source layers; new tests for the real HTTP clients (stub server), errors, DI containers, network monitor, mappers; Home 128, POS 160 | TESTING.md explains the layout and maps every test tool to its Android equivalent |

| 19 | **One-time events** (iOS-only, for learning): `OneTimeEvent<T>` with an id; the toast fix (the same rating twice now restarts the toast); a 🎲 "Surprise me" button where the ViewModel decides the navigation | Events kept as state can't be lost, unlike a `SharedFlow`; the id stops a newer event being cleared |

| 20 | **Payment intents (PaymentSDK 1.5.0)**: `MerchantBackend` + `SandboxMerchantBackend` (server prices the cart, holds the secret key); checkout opens with `PaymentRequest.forPaymentIntent`; the sale is completed on the backend's `paymentStatus`, not the SDK's word; POS 167 tests | a tampered app can't change the price, and a faked or lost SDK result can't mark a sale paid (same as Android) |

Scope: only the Home tab (with detail + reviews) and POS are ported. The other tabs stay placeholders on purpose.


## One-time events (toast, navigation)

**Android:** `SharedFlow` / `Channel` collected in a `LaunchedEffect`. An event is **lost** if nobody collects at
that moment (rotation, app in background). **Here:** Google's newer advice, "UI events as state":

1. The ViewModel stores the event: `toast: OneTimeEvent<String>?`, `navigation: OneTimeEvent<HomeDestination>?`.
2. The screen performs it (shows the toast, pushes the screen).
3. The screen reports back: `.onToastShown(id:)` / `.onNavigationHandled(id:)`, and the ViewModel clears it,
   **only if the id still matches**, so a newer event is never lost. ≈ Now in Android's `userMessageShown(id)`.

`OneTimeEvent` has a `UUID` id, so **the same toast twice is still two events** (the timer restarts).

| Kind | Who decides | Example |
|---|---|---|
| Plain tap → screen | the **view** (no logic) | card tap → detail, like Android's `onNavigateToDetailScreen` |
| Logic → screen | the **ViewModel** → `navigation` event | 🎲 "Surprise me" picks a movie, then the view navigates |
| Message | the **ViewModel** → `toast` event | rating tap; "Nothing loaded yet" |

| iOS keyword | Meaning | Android equivalent |
|---|---|---|
| **`.onChange(of:initial:)`** | run code when a value changes (`initial: true` = also on appear) | `LaunchedEffect(key) { }` |
| **`.task(id:)`** | async work that restarts when `id` changes | `LaunchedEffect(id) { delay(2000) }` |
| **`.toolbar { }`** | buttons in the navigation bar | `TopAppBar(actions = { })` |
| **`.overlay(alignment:)`** | draw on top of a view | a `Box` with an aligned child |
| **`nonisolated`** (on a type) | belongs to no thread, even when the app defaults types to the main actor | a plain immutable data class |
