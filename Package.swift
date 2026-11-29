// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ClaudiusIsland",
    platforms: [.macOS("26.0")],
    products: [
        .executable(name: "ClaudiusIsland", targets: ["ClaudiusIslandApp"]),
        .library(name: "NotifyCore", targets: ["NotifyCore"])
    ],
    targets: [
        .target(name: "NotifyCore"),
        .executableTarget(name: "ClaudiusIslandApp", dependencies: ["NotifyCore"]),
        .testTarget(name: "NotifyCoreTests", dependencies: ["NotifyCore"])
    ],
    swiftLanguageModes: [.v5]
)
