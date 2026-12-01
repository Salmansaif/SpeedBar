// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "SpeedBar",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "SpeedBar",
            path: "Sources/SpeedBar",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
