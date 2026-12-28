// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Skydeck",
    platforms: [.macOS("26.0")],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.1")
    ],
    targets: [
        .executableTarget(name: "Skydeck",
                          dependencies: [.product(name: "Sparkle", package: "Sparkle")],
                          path: "Sources/Skydeck",
                          // Where build.sh puts Sparkle.framework.
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])])
    ]
)
