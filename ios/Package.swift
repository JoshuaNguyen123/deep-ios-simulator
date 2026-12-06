// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DeepCore",
    targets: [
        .target(name: "DeepCore", path: "Core"),
        .testTarget(name: "DeepCoreTests", dependencies: ["DeepCore"], path: "CoreTests")
    ]
)
