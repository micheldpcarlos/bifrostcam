// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "BifrostCam",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "BifrostCam"),
        .executableTarget(name: "bifrostcam-decoder", path: "Sources/Decoder"),
    ]
)
