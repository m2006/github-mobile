// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LanCore",
    products: [
        .library(name: "LanCore", targets: ["LanCore"])
    ],
    targets: [
        .target(name: "LanCore"),
        .testTarget(name: "LanCoreTests", dependencies: ["LanCore"])
    ]
)
