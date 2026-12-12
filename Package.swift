// swift-tools-version: 6.0
import PackageDescription

// InglenookCore holds every rule about access, data and the brain.
// InglenookSocket carries connector messages over a local socket file.
// inglenook-mcp is the command Claude Desktop launches to use Inglenook on a Mac.
// None of them has UI or Apple-only frameworks, so CI tests them on Linux too.
let package = Package(
    name: "InglenookCore",
    platforms: [.iOS(.v18), .macOS(.v15), .watchOS(.v11)],
    products: [
        .library(name: "InglenookCore", targets: ["InglenookCore"]),
        .library(name: "InglenookSocket", targets: ["InglenookSocket"]),
        .executable(name: "inglenook-mcp", targets: ["inglenook-mcp"])
    ],
    dependencies: [
        // Only used on Linux, where CryptoKit does not exist. Apple builds use CryptoKit.
        .package(url: "https://github.com/apple/swift-crypto.git", "3.0.0"..<"6.0.0")
    ],
    targets: [
        .target(
            name: "InglenookCore",
            dependencies: [
                .product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.linux]))
            ]
        ),
        .target(name: "InglenookSocket"),
        .executableTarget(name: "inglenook-mcp", dependencies: ["InglenookCore", "InglenookSocket"]),
        .testTarget(name: "InglenookCoreTests", dependencies: ["InglenookCore", "InglenookSocket"])
    ]
)
