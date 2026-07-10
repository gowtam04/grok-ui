// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GrokStorage",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "GrokStorage",
            targets: ["GrokStorage"]
        ),
    ],
    dependencies: [
        .package(path: "../GrokDomain"),
    ],
    targets: [
        .target(
            name: "GrokStorage",
            dependencies: ["GrokDomain"]
        ),
        .testTarget(
            name: "GrokStorageTests",
            dependencies: [
                "GrokStorage",
                "GrokDomain",
            ]
        ),
    ]
)
