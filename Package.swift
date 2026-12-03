// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TrafficControl",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "TrafficControl", targets: ["TrafficControl"]),
        .library(name: "SpeedControlCore", targets: ["SpeedControlCore"])
    ],
    targets: [
        .target(name: "SpeedControlCore"),
        .executableTarget(
            name: "TrafficControl",
            dependencies: ["SpeedControlCore"],
            path: "Sources/TrafficControl"
        ),
        .testTarget(
            name: "SpeedControlCoreTests",
            dependencies: ["SpeedControlCore"],
            path: "Tests/SpeedControlCoreTests"
        )
    ]
)
