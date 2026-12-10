// swift-tools-version: 6.0
import PackageDescription

// HomebaseCore holds every rule about access, data and the brain.
// HomebaseSocket carries connector messages over a local socket file.
// homebase-mcp is the command Claude Desktop launches to use Homebase on a Mac.
// None of them has UI or Apple-only frameworks, so CI tests them on Linux too.
let package = Package(
    name: "HomebaseCore",
    platforms: [.iOS(.v18), .macOS(.v15), .watchOS(.v11)],
    products: [
        .library(name: "HomebaseCore", targets: ["HomebaseCore"]),
        .library(name: "HomebaseSocket", targets: ["HomebaseSocket"]),
        .executable(name: "homebase-mcp", targets: ["homebase-mcp"])
    ],
    dependencies: [
        // Only used on Linux, where CryptoKit does not exist. Apple builds use CryptoKit.
        .package(url: "https://github.com/apple/swift-crypto.git", "3.0.0"..<"6.0.0")
    ],
    targets: [
        .target(
            name: "HomebaseCore",
            dependencies: [
                .product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.linux]))
            ]
        ),
        .target(name: "HomebaseSocket"),
        .executableTarget(name: "homebase-mcp", dependencies: ["HomebaseCore", "HomebaseSocket"]),
        .testTarget(name: "HomebaseCoreTests", dependencies: ["HomebaseCore", "HomebaseSocket"])
    ]
)
