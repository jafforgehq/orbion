// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OrbionKit",
    platforms: [.macOS("15.1")],
    products: [
        .library(name: "OrbionKit", targets: ["OrbionKit"])
    ],
    // Matches the Orbion app target's SWIFT_VERSION = 5.0 so extracting these
    // sources into a package is a pure move with no semantic change. Adopting
    // Swift 6 strict concurrency is a deliberate follow-up, not a side effect.
    targets: [
        .target(name: "OrbionKit", swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(
            name: "OrbionKitTests",
            dependencies: ["OrbionKit"],
            swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
