// swift-tools-version:6.4
import PackageDescription

/// What Xcode 27 turns on for a new app: the two settings behind approachable concurrency,
/// and imports that each file has to name itself.
let modern: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("MemberImportVisibility")
]

let package = Package(
    name: "ImperatorIsland",
    // The oldest macOS the app runs on. The SDK stamp is a separate number, and
    // `make bundle` sets it: see SDK_STAMP in the Makefile.
    platforms: [.macOS("27.3")],
    products: [
        .executable(name: "ImperatorIsland", targets: ["ImperatorIslandApp"])
    ],
    targets: [
        .target(
            name: "IslandCore",
            path: "Sources/IslandCore",
            swiftSettings: modern
        ),
        // Main actor by default is what makes Swift 6 mode affordable for an
        // AppKit and SwiftUI app: the work is main actor work anyway.
        .executableTarget(
            name: "ImperatorIslandApp",
            dependencies: ["IslandCore"],
            path: "Sources/ImperatorIslandApp",
            swiftSettings: modern + [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(
            name: "IslandCoreTests",
            dependencies: ["IslandCore"],
            path: "Tests/IslandCoreTests",
            swiftSettings: modern
        ),
        .testTarget(
            name: "ImperatorIslandAppTests",
            dependencies: ["ImperatorIslandApp", "IslandCore"],
            path: "Tests/ImperatorIslandAppTests",
            swiftSettings: modern + [.defaultIsolation(MainActor.self)]
        )
    ]
)
