// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "OpenCodeUsage",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "OpenCodeUsage", targets: ["OpenCodeUsage"]),
    ],
    targets: [
        .target(
            name: "OpenCodeUsageCore",
            path: "Sources/OpenCodeUsageCore"
        ),
        .executableTarget(
            name: "OpenCodeUsage",
            dependencies: ["OpenCodeUsageCore"],
            path: "Sources/OpenCodeUsage"
        ),
        .testTarget(
            name: "OpenCodeUsageTests",
            dependencies: ["OpenCodeUsageCore"],
            path: "Tests/OpenCodeUsageTests"
        ),
    ]
)
