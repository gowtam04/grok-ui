// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GrokDomain",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "GrokDomain",
            targets: ["GrokDomain"]
        ),
    ],
    targets: [
        .target(
            name: "GrokDomain"
        ),
        .testTarget(
            name: "GrokDomainTests",
            dependencies: ["GrokDomain"]
        ),
    ]
)
