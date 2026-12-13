# Testing guide (Entertainment-iOS)

Unit tests live inside each Swift package, mirroring its source folders (≈ `src/test` mirroring `src/main`).

| Package | Tests | Run |
|---|---|---|
| Home (Trending / Popular / Top Rated / Detail / Reviews / AI Take) | 133 | `cd Packages/Home && swift test` |
| POS | 160 | `cd Packages/POS && swift test` |

In Xcode: open the package folder (or the app), press **⌘6** for the Test navigator, **⌘U** to run all, or click the
◇ next to a single test.

## Layout

```
Packages/Home/Tests/HomeTests/
├── Support/        TestDoubles (fakes), TestData (builders + HomeFixture), StubURLProtocol (≈ MockWebServer), AsyncTestHelpers
├── Core/
│   ├── Domain/     AppErrorTests (errors print like Kotlin toString, AppResult, Resource)
│   ├── Networking/ SafeNetworkTests, CancellationTests, TMDBClientTests (real HTTP code vs a stub server)
│   └── AI/         FoundationModelsTextGeneratorTests (opt-in, real on-device model)
├── Movies/
│   ├── Data/       MovieDataMapperTests (DTO → Domain, Domain ⇄ DB row), OfflineFirstRepoTests (in-memory DB)
│   └── Domain/     MovieUseCaseTests
├── Reviews/
│   ├── Data/       ReviewsDataMapperTests, ReviewsRepoImplTests
│   ├── Domain/     AiTakeParserTests, AiTakePromptBuilderTests, ReviewTrimmerTests, GetAiTakeUseCaseTests
│   └── Presentation/ MovieReviewsViewModelTests
├── Presentation/   HomeViewModelTests, MediaDetailsViewModelTests, MediaFormatterTests
└── DI/             HomeContainerTests (the real graph, offline)

Packages/POS/Tests/POSTests/
├── Support/        TestDoubles, Fixtures (RepoFixture, ServerFixture), AsyncTestHelpers
├── Domain/         ProductCatalogTests, PosModelsTests, ConflictResolverTests
├── Data/           OfflineFirstPosRepositoryTests
│   ├── Remote/     MockBackendTests, MockPosServerTests
│   ├── Sync/       PosSyncWorkerTests, PosSyncSchedulerTests
│   ├── Payment/    SimulatedPaymentProcessorTests
│   ├── Scanner/    SimulatedBarcodeScannerTests
│   └── Network/    SystemNetworkMonitorTests
├── Presentation/   PosViewModelTests, ActivityViewModelTests, TransactionDetailViewModelTests, SyncLabViewModelTests, PaymentSdkResultsTests
└── DI/             PosContainerTests
```

## Android → iOS testing cheat sheet

| Android | iOS (Swift Testing) | Example in these tests |
|---|---|---|
| JUnit `@Test fun \`name\`()` | `@Test func \`name\`()` | every test |
| a test class | `@Suite struct …Tests` (a fresh copy per test ≈ `@Before`) | every file |
| `assertEquals(a, b)` / Truth | `#expect(a == b)` (prints both sides on failure) | everywhere |
| `checkNotNull(x)` / `requireNotNull` | `let x = try #require(optional)` (stops the test if nil) | API tests |
| `assertThrows<E> { }` | `#expect(throws: E.self) { }` or `#expect(throws: exactValue) { }` | repository tests |
| `@ParameterizedTest` | `@Test(arguments: [...])` | error-mapping tables |
| `runTest { }` | just make the test `async` and `await` | view model tests |
| `Dispatchers.setMain(testDispatcher)` | `@MainActor` on the suite | view model suites |
| `advanceUntilIdle()` | `await` the `Task` the method returns, or `eventually { }` | view model tests |
| Turbine `flow.test { awaitItem() }` | `firstMatch(stream) { ... }` helper | repository `observe()` tests |
| MockK `every { } returns` | a small hand-written fake (`Fake…`) | `Support/TestDoubles.swift` |
| OkHttp `MockWebServer` | `StubURLProtocol` (a `URLProtocol`) | `…API…Tests` |
| `Room.inMemoryDatabaseBuilder` | SwiftData `isStoredInMemoryOnly: true` | repository tests |
| `@Ignore` / device-only test | `@Test(.enabled(if: ...))` | on-device AI test |
| run tests in order | `@Suite(.serialized)` | shared-server suites |
| `internal` visible to tests in same module | `@testable import Module` | every file |
| `src/test` mirrors `src/main` | test folders mirror source folders | this layout |

**Conventions:** test names are sentences in backticks (≈ Kotlin backtick names). Each file starts with a header:
which layer it tests and its Android equivalent. Shared fakes and fixtures live in `Support/`.

**What is NOT unit tested, on purpose:** SwiftUI screens. On Android you would test Compose with
`createComposeRule()` in `androidTest`; the iOS equivalent is a separate **UI test target** (XCUITest) that taps the
real app. Screens here are checked with `#Preview` and by running the app; all their logic lives in view models,
which are fully tested.

