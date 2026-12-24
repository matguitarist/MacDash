// swift-tools-version:6.2
// MacDash Agent — menu bar app that streams Mac stats to a phone panel.

import PackageDescription

let package = Package(
    name: "MacDashAgent",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/matguitarist/ProcessKit", from: "0.5.0"),
    ],
    targets: [
        .executableTarget(
            name: "MacDashAgent",
            dependencies: [.product(name: "ProcessKit", package: "ProcessKit")],
            path: "Sources/MacDashAgent",
            swiftSettings: [
                // UI code needs no annotations; the server and samplers opt out
                // with `nonisolated` and run on the server's queue.
                .defaultIsolation(MainActor.self),
            ]
        ),
        .testTarget(
            name: "MacDashAgentTests",
            dependencies: ["MacDashAgent"],
            path: "Tests/MacDashAgentTests"
        ),
    ]
)
