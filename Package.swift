// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "LegacyGPSReviver",
    defaultLocalization: "nl",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "LegacyGPSReviverKit", resources: [.process("Resources")]),
        .executableTarget(name: "LegacyGPSReviver", dependencies: ["LegacyGPSReviverKit"],
                          swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(name: "LegacyGPSReviverKitTests", dependencies: ["LegacyGPSReviverKit"])
    ]
)
