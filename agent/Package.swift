// swift-tools-version:5.9
// MacDash Agent — menu bar app that streams Mac stats to a phone panel.

import PackageDescription

let package = Package(
    name: "MacDashAgent",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "MacDashAgent",
            path: "Sources/MacDashAgent"
        )
    ]
)
