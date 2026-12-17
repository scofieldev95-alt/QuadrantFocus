// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "QuadrantFocus",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(
            name: "QuadrantFocus",
            path: "Sources/QuadrantFocus",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
