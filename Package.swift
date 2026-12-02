// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "DynamicNotch",
    platforms: [.macOS("14.2")], // Core Audio process taps
    dependencies: [
        .package(url: "https://github.com/SimplyDanny/SwiftLintPlugins", exact: "0.65.1")
    ],
    targets: [
        .executableTarget(
            name: "DynamicNotch",
            plugins: [.plugin(name: "SwiftLintBuildToolPlugin", package: "SwiftLintPlugins")]
        ),
        .testTarget(
            name: "DynamicNotchTests",
            dependencies: ["DynamicNotch"],
            plugins: [.plugin(name: "SwiftLintBuildToolPlugin", package: "SwiftLintPlugins")]
        )
    ]
)
