// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Blitzbild",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "Blitzbild"),
        .testTarget(name: "BlitzbildTests", dependencies: ["Blitzbild"]),
    ],
    swiftLanguageModes: [.v5]
)
