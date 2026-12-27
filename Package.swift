// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Blitzbild",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Blitzbild"),
        .testTarget(name: "BlitzbildTests", dependencies: ["Blitzbild"]),
    ]
)
