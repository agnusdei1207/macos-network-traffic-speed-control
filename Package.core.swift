// swift-tools-version:5.9
// Docker(Linux)에서 SwiftUI 없이 순수 로직만 빌드·테스트하기 위한 매니페스트.
import PackageDescription

let package = Package(
    name: "SpeedControlCore",
    targets: [
        .target(name: "SpeedControlCore"),
        .testTarget(name: "SpeedControlCoreTests", dependencies: ["SpeedControlCore"])
    ]
)
