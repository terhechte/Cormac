// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Cormac",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .executable(name: "Cormac", targets: ["Cormac"]),
    ],
    targets: [
        .executableTarget(
            name: "Cormac",
            dependencies: ["GhosttyKit"],
            linkerSettings: [
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedLibrary("c++"),
            ]
        ),
        .binaryTarget(
            name: "GhosttyKit",
            path: "Vendor/ghostty/macos/GhosttyKit.xcframework"
        ),
    ]
)
