// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Snapquill",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "SnipCore"),
        .executableTarget(name: "Snapquill", dependencies: ["SnipCore"]),
        .testTarget(name: "SnipCoreTests", dependencies: ["SnipCore"]),
    ]
)
