// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WorkoutCore",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [.library(name: "WorkoutCore", targets: ["WorkoutCore"])],
    targets: [
        .target(name: "WorkoutCore", resources: [.process("Resources")]),
        .testTarget(name: "WorkoutCoreTests", dependencies: ["WorkoutCore"]),
    ]
)
