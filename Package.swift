// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DBoss",
    platforms: [.macOS("14.2")],
    targets: [
        .executableTarget(
            name: "DBoss",
            path: "Sources/DBoss",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
