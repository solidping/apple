// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SolidPingKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v17), .macOS(.v14), .watchOS(.v10)],
    products: [.library(name: "SolidPingKit", targets: ["SolidPingKit"])],
    targets: [
        .target(name: "SolidPingKit", resources: [.process("Resources")]),
        .testTarget(name: "SolidPingKitTests", dependencies: ["SolidPingKit"]),
    ]
)
