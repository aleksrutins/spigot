// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "spigot",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SpigotKit", targets: ["SpigotKit"]),
        .executable(name: "spigot", targets: ["spigot"]),
        .executable(name: "SpigotApp", targets: ["SpigotApp"]),
    ],
    targets: [
        .target(
            name: "CLibArchive",
            linkerSettings: [.linkedLibrary("archive")]
        ),
        .target(
            name: "SpigotKit",
            dependencies: ["CLibArchive"],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")]
        ),
        .executableTarget(
            name: "spigot",
            dependencies: ["SpigotKit"],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")]
        ),
        .executableTarget(
            name: "SpigotApp",
            dependencies: ["SpigotKit"],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")]
        ),
        .testTarget(name: "SpigotKitTests", dependencies: ["SpigotKit", "spigot"]),
    ]
)
