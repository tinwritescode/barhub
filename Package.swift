// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "BarHub",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "BarHubCore", targets: ["BarHubCore"]),
        .executable(name: "BarHub", targets: ["BarHub"]),
        // Distinct name from "BarHub" so macOS case-insensitive APFS doesn't overwrite one binary with the other.
        .executable(name: "barhub-cli", targets: ["BarHubCLI"]),
    ],
    targets: [
        .target(
            name: "BarHubCore",
            path: "Sources/BarHubCore"
        ),
        .executableTarget(
            name: "BarHub",
            dependencies: ["BarHubCore"],
            path: "Sources/BarHub"
        ),
        .executableTarget(
            name: "BarHubCLI",
            dependencies: ["BarHubCore"],
            path: "Sources/BarHubCLI"
        ),
        .testTarget(
            name: "BarHubCoreTests",
            dependencies: ["BarHubCore"],
            path: "Tests/BarHubCoreTests"
        ),
    ]
)
