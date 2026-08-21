// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "EventPipe",
    platforms: [
        .iOS(.v15),
        .macOS(.v12),
    ],
    products: [
        .library(name: "EventPipe", targets: ["EventPipe"]),
    ],
    targets: [
        .target(
            name: "EventPipe",
            path: "Sources/EventPipe"
        ),
        .testTarget(
            name: "EventPipeTests",
            dependencies: ["EventPipe"],
            path: "Tests/EventPipeTests"
        ),
    ]
)
