// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Snapquill",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.0"),
    ],
    targets: [
        .target(name: "SnipCore"),
        .executableTarget(
            name: "Snapquill",
            dependencies: ["SnipCore", "Sparkle"],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "SnipCoreTests", dependencies: ["SnipCore"]),
    ]
)
