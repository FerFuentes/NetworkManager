// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "NetworkManager",
    platforms: [
        .iOS(.v16),
        .watchOS(.v9),
        .macOS(.v13)
    ],
    products: [
        .library(name: "NetworkManager", targets: ["NetworkManager"])
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-docc-plugin", from: "1.4.0")
    ],
    targets: [
        .target(name: "NetworkManager"),
        .testTarget(name: "NetworkManagerTests", dependencies: ["NetworkManager"])
    ]
)
