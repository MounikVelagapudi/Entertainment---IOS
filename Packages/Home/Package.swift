// swift-tools-version: 6.0
// The Home tab (Trending / Popular / Top Rated) as a local Swift Package.
// ≈ Android's `:feature:tabs:tmdb:{trending, popular, toprated, presentation}` + the movie parts of `:core`.

import PackageDescription

let package = Package(
    name: "Home",
    platforms: [.iOS(.v17), .macOS(.v14)], // macOS only so `swift test` runs on the Mac
    products: [
        .library(name: "Home", targets: ["Home"]),
    ],
    targets: [
        // No dependencies: URLSession, SwiftData and SwiftUI all come with iOS (≈ no Retrofit/Room/Coil needed).
        .target(name: "Home"),
        .testTarget(name: "HomeTests", dependencies: ["Home"]),
    ],
    swiftLanguageModes: [.v6]
)
