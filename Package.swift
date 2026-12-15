// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Takti",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "PaceCore", targets: ["PaceCore"]),
        .library(name: "TaktiCore", targets: ["TaktiCore"]),
        .executable(name: "takti", targets: ["takti"]),
        .executable(name: "TaktiApp", targets: ["TaktiApp"]),
    ],
    targets: [
        .target(name: "PaceCore"),
        .target(name: "TaktiCore", dependencies: ["PaceCore"]),
        .executableTarget(name: "takti", dependencies: ["TaktiCore", "PaceCore"]),
        .executableTarget(name: "TaktiApp", dependencies: ["TaktiCore", "PaceCore"]),
        .testTarget(name: "PaceCoreTests", dependencies: ["PaceCore"]),
        .testTarget(name: "TaktiCoreTests", dependencies: ["TaktiCore", "PaceCore"]),
    ]
)
