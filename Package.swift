// swift-tools-version: 6.0
import PackageDescription

let lang: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "OpenSignBridge",
    platforms: [.macOS("26.0")],
    products: [
        .executable(name: "OpenSignBridge", targets: ["OpenSignBridge"]),
        .executable(name: "osb-replay", targets: ["osb-replay"]),
        .library(name: "OSBCore", targets: ["OSBCore"]),
    ],
    targets: [
        // Pure logic + macOS injection primitives. No UI, no camera: testable headless.
        .target(name: "OSBCore", swiftSettings: lang),
        // Menu-bar app: camera, Vision, HUD, hotkeys, recording UI.
        .executableTarget(name: "OpenSignBridge", dependencies: ["OSBCore"], swiftSettings: lang),
        // Plays a captured session back through the pipeline; for bug reports and CI.
        .executableTarget(name: "osb-replay", dependencies: ["OSBCore"], swiftSettings: lang),
        .testTarget(
            name: "OSBCoreTests",
            dependencies: ["OSBCore"],
            exclude: ["Fixtures"],
            swiftSettings: lang
        ),
    ]
)
