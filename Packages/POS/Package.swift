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
        // The in-house PaymentSDK, as a LOCAL package ≈ `implementation(libs.paymentsdk)`.
        // Android pulls a versioned artifact from mavenLocal; here it's the folder on disk (see README).
        // `package:` below is the package's IDENTITY: the folder name here (`PaymentSDK-iOS`), or the repo name for a
        // URL. Not the `name:` inside its Package.swift.
        .package(path: "../../../PaymentSDK-iOS"),
    ],
    targets: [
        .target(name: "POS", dependencies: [.product(name: "PaymentSDK", package: "PaymentSDK-iOS")]),
        .testTarget(name: "POSTests", dependencies: ["POS", .product(name: "PaymentSDK", package: "PaymentSDK-iOS")]),
    ],
    swiftLanguageModes: [.v6]
)
