// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SonicVisualZ",
    platforms: [.macOS("14.2")],
    targets: [
        .executableTarget(name: "SonicVisualZ", path: "Sources/SonicVisualZ")
    ]
)
