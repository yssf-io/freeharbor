// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "QBitMac",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "QBitAPI", targets: ["QBitAPI"]),
        .library(name: "QBitMacCore", targets: ["QBitMacCore"]),
        .executable(name: "QBitMac", targets: ["QBitMac"])
    ],
    targets: [
        .target(name: "QBitAPI"),
        .target(name: "QBitMacCore", dependencies: ["QBitAPI"]),
        .executableTarget(name: "QBitMac", dependencies: ["QBitAPI", "QBitMacCore"]),
        .testTarget(name: "QBitAPITests", dependencies: ["QBitAPI"]),
        .testTarget(name: "QBitMacCoreTests", dependencies: ["QBitAPI", "QBitMacCore"])
    ]
)
