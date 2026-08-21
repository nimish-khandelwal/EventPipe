// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "EventPipeKit",
    platforms: [
        .iOS(.v15),
        .macOS(.v12),
    ],
    products: [
        .library(name: "EventPipeKit", targets: ["EventPipeKit"]),
    ],
    targets: [
        .target(
            name: "EventPipeKit",
            path: "Sources/EventPipeKit"
        ),
        .testTarget(
            name: "EventPipeTests",
            dependencies: ["EventPipeKit"],
            path: "Tests/EventPipeTests"
        ),
    ]
)
