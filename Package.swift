// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "AbacaMirror",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .library(name: "AbacaMirrorCore", targets: ["AbacaMirrorCore"]),
        .executable(name: "AbacaMirrorApp", targets: ["AbacaMirrorApp"]),
        .executable(name: "abacamirror", targets: ["abacamirror"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.3.0")
    ],
    targets: [
        // Shared core library: models, engine, storage, calendar access
        .target(
            name: "AbacaMirrorCore",
            path: "Sources/AbacaMirrorCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // SwiftUI windowed application for rule configuration and log viewing
        .executableTarget(
            name: "AbacaMirrorApp",
            dependencies: ["AbacaMirrorCore"],
            path: "Sources/AbacaMirrorApp",
            exclude: ["Info.plist"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // CLI executable invoked by launchd and interactive use
        .executableTarget(
            name: "abacamirror",
            dependencies: [
                "AbacaMirrorCore",
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ],
            path: "Sources/abacamirror",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Unit tests for the core library
        .testTarget(
            name: "AbacaMirrorCoreTests",
            dependencies: ["AbacaMirrorCore"],
            path: "Tests/AbacaMirrorCoreTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
