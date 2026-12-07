// swift-tools-version: 6.0
import PackageDescription

// HomebaseCore holds every rule about access, data and the brain.
// It has no UI and no Apple-only frameworks, so CI can test it on Linux too.
let package = Package(
    name: "HomebaseCore",
    platforms: [.iOS(.v18), .macOS(.v15), .watchOS(.v11)],
    products: [
        .library(name: "HomebaseCore", targets: ["HomebaseCore"])
    ],
    dependencies: [
        // Only used on Linux, where CryptoKit does not exist. Apple builds use CryptoKit.
        .package(url: "https://github.com/apple/swift-crypto.git", "3.0.0"..<"5.0.0")
    ],
    targets: [
        .target(
            name: "HomebaseCore",
            dependencies: [
                .product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.linux]))
            ]
        ),
        .testTarget(name: "HomebaseCoreTests", dependencies: ["HomebaseCore"])
    ]
)
