// swift-tools-version: 6.0
// The POS feature as a local Swift Package ≈ Android's `:feature:tabs:pos` Gradle module (its build.gradle.kts).

import PackageDescription

let package = Package(
    name: "POS",
    // iOS 17 (≈ minSdk). macOS 14 only so `swift test` can run on the Mac.
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "POS", targets: ["POS"]),
    ],
    dependencies: [
        // The in-house PaymentSDK, from its GitHub repo by VERSION ≈ `implementation("com.paymentsdk:paymentsdk:2.0.0")`.
        // `from: "2.0.0"` = any 2.x.x (fixes and features, never a breaking 3.0.0) ≈ Gradle's `2.+`, but the exact
        // version is pinned in Package.resolved (≈ a Gradle lock file), so builds don't change by themselves.
        // Developing the SDK and the app together? Temporarily use `.package(path: "../../../PaymentSDK-iOS")`.
        .package(url: "https://github.com/MounikVelagapudi/PaymentSDK-IOS", from: "2.0.0"),
    ],
    targets: [
        // `package:` is the package's IDENTITY: the last part of the URL (`PaymentSDK-IOS`), not the `name:` inside
        // its Package.swift.
        .target(name: "POS", dependencies: [.product(name: "PaymentSDK", package: "PaymentSDK-IOS")]),
        .testTarget(name: "POSTests", dependencies: ["POS", .product(name: "PaymentSDK", package: "PaymentSDK-IOS")]),
    ],
    swiftLanguageModes: [.v6]
)
