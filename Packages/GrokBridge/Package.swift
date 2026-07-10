// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GrokBridge",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "GrokBridge",
            targets: ["GrokBridge"]
        ),
    ],
    dependencies: [
        .package(path: "../GrokDomain"),
    ],
    targets: [
        .target(
            name: "GrokBridge",
            dependencies: ["GrokDomain"]
        ),
        .testTarget(
            name: "GrokBridgeTests",
            dependencies: [
                "GrokBridge",
                "GrokDomain",
            ]
        ),
    ]
)
