// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "VideoCompressor",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "VideoCompressor",
            path: "Sources"
        )
    ]
)
