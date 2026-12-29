// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "GameKeyGuard",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "GameKeyGuardCore",
            targets: ["GameKeyGuardCore"]
        ),
        .executable(
            name: "GameKeyGuard",
            targets: ["GameKeyGuard"]
        ),
        .executable(
            name: "gamekeyguard-watchdog",
            targets: ["gamekeyguard-watchdog"]
        )
    ],
    targets: [
        .target(
            name: "GameKeyGuardCore",
            path: "Sources/GameKeyGuardCore"
        ),
        .executableTarget(
            name: "GameKeyGuard",
            dependencies: ["GameKeyGuardCore"],
            path: "Sources/GameKeyGuardApp"
        ),
        .executableTarget(
            name: "gamekeyguard-watchdog",
            dependencies: ["GameKeyGuardCore"],
            path: "Sources/GameKeyGuardWatchdog"
        ),
        .testTarget(
            name: "GameKeyGuardCoreTests",
            dependencies: ["GameKeyGuardCore"],
            path: "Tests/GameKeyGuardCoreTests"
        )
    ]
)
