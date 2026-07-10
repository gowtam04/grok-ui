// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GrokAgentFiles",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "GrokAgentFiles",
            targets: ["GrokAgentFiles"]
        ),
    ],
    dependencies: [
        .package(path: "../GrokDomain"),
        .package(url: "https://github.com/jpsim/Yams.git", from: "5.0.0"),
    ],
    targets: [
        .target(
            name: "GrokAgentFiles",
            dependencies: [
                "GrokDomain",
                "Yams",
            ]
        ),
        .testTarget(
            name: "GrokAgentFilesTests",
            dependencies: [
                "GrokAgentFiles",
                "GrokDomain",
            ],
            resources: [
                .copy("Fixtures"),
            ]
        ),
    ]
)
