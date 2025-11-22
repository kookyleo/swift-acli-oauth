// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "SwiftAcliOAuth",
    platforms: [
        .iOS(.v15),
        .macOS(.v12),
        .tvOS(.v15),
        .watchOS(.v8)
    ],
    products: [
        .library(
            name: "SwiftAcliOAuth",
            targets: ["SwiftAcliOAuth"]),
    ],
    targets: [
        .target(
            name: "SwiftAcliOAuth"),
        .testTarget(
            name: "SwiftAcliOAuthTests",
            dependencies: ["SwiftAcliOAuth"]
        ),
    ]
)
