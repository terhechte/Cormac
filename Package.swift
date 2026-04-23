// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Cormac",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .executable(name: "Cormac", targets: ["Cormac"]),
        .library(name: "GridLinked", targets: ["GridLinked"]),
    ],
    targets: [
        .executableTarget(
            name: "Cormac",
            dependencies: ["GhosttyKit", "GridLinked"],
            resources: [
                .copy("Resources/fonts/Inconsolata.ttf"),
            ],
            linkerSettings: [
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedLibrary("c++"),
            ]
        ),
        .target(
            name: "GridLinked"
        ),
        .binaryTarget(
            name: "GhosttyKit",
            path: "Vendor/ghostty/macos/GhosttyKit.xcframework"
        ),
    ]
)
