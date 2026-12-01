// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Resonant",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Resonant", targets: ["ResonantApp"])],
    targets: [
        .target(name: "ResonantCore"),
        .target(name: "ResonantAudio", dependencies: ["ResonantCore"]),
        .executableTarget(name: "ResonantApp", dependencies: ["ResonantCore", "ResonantAudio"], resources: [.process("Resources")]),
        .executableTarget(name: "ResonantChecks", dependencies: ["ResonantCore", "ResonantAudio"], path: "Tests/ResonantCoreTests")
    ]
)
