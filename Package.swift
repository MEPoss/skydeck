// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Skydeck",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(name: "Skydeck", path: "Sources/Skydeck")
    ]
)
