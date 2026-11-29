// swift-tools-version:6.4
import PackageDescription

let package = Package(
    name: "ImperatorIsland",
    // The newest minor version, so the binary is stamped with the SDK it was
    // compiled against and draws current controls. SwiftPM takes the stamp from
    // here, not from the SDK it finds.
    platforms: [.macOS("27.2")],
    products: [
        .executable(name: "ImperatorIsland", targets: ["ImperatorIslandApp"]),
        .library(name: "IslandCore", targets: ["IslandCore"])
    ],
    targets: [
        .target(
            name: "IslandCore",
            path: "Sources/IslandCore",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        // Main actor by default is what makes Swift 6 mode affordable for an
        // AppKit and SwiftUI app: the work is main actor work anyway.
        .executableTarget(
            name: "ImperatorIslandApp",
            dependencies: ["IslandCore"],
            path: "Sources/ImperatorIslandApp",
            swiftSettings: [.defaultIsolation(MainActor.self), .swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "IslandCoreTests",
            dependencies: ["IslandCore"],
            path: "Tests/IslandCoreTests",
            swiftSettings: [.swiftLanguageMode(.v6)]
        )
    ]
)
