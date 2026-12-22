// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Takti",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "PaceCore", targets: ["PaceCore"]),
        .library(name: "TaktiCore", targets: ["TaktiCore"]),
        .executable(name: "takti", targets: ["takti"]),
        .executable(name: "EevnWidget", targets: ["EevnWidget"]),
        .executable(name: "TaktiApp", targets: ["TaktiApp"]),
    ],
    targets: [
        .target(name: "PaceCore"),
        .target(name: "TaktiCore", dependencies: ["PaceCore"]),
        .executableTarget(name: "takti", dependencies: ["TaktiCore", "PaceCore"]),
        .target(name: "TaktiUI", dependencies: ["TaktiCore", "PaceCore"]),
        .executableTarget(name: "TaktiApp", dependencies: ["TaktiCore", "PaceCore", "TaktiUI"]),
        // The widget extension. Its entry point must be _NSExtensionMain (Xcode sets this on its
        // own): with the plain main, macOS crashes the extension and never lists the widgets.
        .executableTarget(name: "EevnWidget", dependencies: ["TaktiCore", "PaceCore", "TaktiUI"],
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"])]),
        .testTarget(name: "PaceCoreTests", dependencies: ["PaceCore"]),
        .testTarget(name: "TaktiCoreTests", dependencies: ["TaktiCore", "PaceCore"]),
    ]
)
