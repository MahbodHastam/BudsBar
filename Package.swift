// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BudsBar",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "BudsProtocol"),
        .executableTarget(
            name: "BudsBar",
            dependencies: ["BudsProtocol"],
            // IOBluetooth predates Swift concurrency; its delegates are not annotated.
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "BudsProtocolTests", dependencies: ["BudsProtocol"]),
    ]
)
