// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "EdgeGlide",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "EdgeGlide", dependencies: ["TrackpadBridge"]),
        .target(name: "TrackpadBridge", linkerSettings: [.linkedFramework("CoreFoundation")])
    ]
)
