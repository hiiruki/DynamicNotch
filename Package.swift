// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "DynamicNotch",
    platforms: [.macOS("14.2")], // Core Audio process taps
    targets: [.executableTarget(name: "DynamicNotch")]
)
