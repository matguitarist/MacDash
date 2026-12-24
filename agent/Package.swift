// swift-tools-version:6.2
// MacDash's Mac app: a menu bar icon that streams Mac stats to a phone panel.

import PackageDescription

let package = Package(
    name: "MacDashAgent",
    platforms: [.macOS(.v15)],
    dependencies: [
        // Sparkle updates, language, theme, menus and Help, shared by my Mac apps. Brings Sparkle.
        .package(url: "https://github.com/matguitarist/AppShellKit", from: "0.5.0"),
        .package(url: "https://github.com/matguitarist/AppTestKit", from: "0.4.0"),
        .package(url: "https://github.com/matguitarist/ProcessKit", from: "0.5.0"),
    ],
    targets: [
        .executableTarget(
            name: "MacDashAgent",
            dependencies: [
                .product(name: "AppShellDesign", package: "AppShellKit"),
                .product(name: "AppShellUpdates", package: "AppShellKit"),
                .product(name: "AppTestKit", package: "AppTestKit"),
                .product(name: "ProcessKit", package: "ProcessKit"),
            ],
            path: "Sources/MacDashAgent",
            swiftSettings: [
                // UI code needs no annotations; the server and samplers opt out
                // with `nonisolated` and run on the server's queue.
                .defaultIsolation(MainActor.self),
            ],
            // Sparkle.framework sits in Contents/Frameworks (scripts/build-agent-app.sh copies it).
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(
            name: "MacDashAgentTests",
            dependencies: ["MacDashAgent"],
            path: "Tests/MacDashAgentTests"
        ),
    ]
)
