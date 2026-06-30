// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "NetworkMonitor",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "NetworkMonitor", targets: ["NetworkMonitor"])
    ],
    targets: [
        .executableTarget(
            name: "NetworkMonitor"
        )
    ]
)
