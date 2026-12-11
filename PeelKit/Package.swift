// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PeelKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "PeelKit", targets: ["PeelKit"]),
    ],
    targets: [
        .target(name: "PeelKit"),
        .testTarget(name: "PeelKitTests", dependencies: ["PeelKit"]),
    ]
)
