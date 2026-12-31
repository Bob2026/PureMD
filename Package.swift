// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PureMD",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "PureMDCore", targets: ["PureMDCore"]),
        .executable(name: "PureMD", targets: ["PureMDApp"])
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-cmark.git", branch: "gfm")
    ],
    targets: [
        .target(
            name: "PureMDCore",
            dependencies: [
                .product(name: "cmark-gfm", package: "swift-cmark"),
                .product(name: "cmark-gfm-extensions", package: "swift-cmark")
            ]
        ),
        .executableTarget(
            name: "PureMDApp",
            dependencies: ["PureMDCore"]
        ),
        .testTarget(
            name: "PureMDCoreTests",
            dependencies: ["PureMDCore"]
        )
    ]
)
