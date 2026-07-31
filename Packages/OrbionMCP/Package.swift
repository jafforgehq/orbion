// swift-tools-version: 6.0
import PackageDescription

// Deliberately a separate package from OrbionKit: the Orbion app must not pull
// the MCP SDK into its dependency graph just because a helper binary needs it.
let package = Package(
    name: "OrbionMCP",
    platforms: [.macOS("15.1")],
    products: [
        .executable(name: "orbion-mcp", targets: ["orbion-mcp"])
    ],
    dependencies: [
        .package(path: "../OrbionKit"),
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", from: "0.9.0"),
    ],
    targets: [
        .executableTarget(
            name: "orbion-mcp",
            dependencies: [
                .product(name: "OrbionKit", package: "OrbionKit"),
                .product(name: "MCP", package: "swift-sdk"),
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
