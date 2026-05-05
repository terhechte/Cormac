// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "RighterKit",
    platforms: [
        .iOS(.v15),
        .macOS(.v13)
    ],
    products: [
        .library(name: "RighterKit", targets: ["RighterKit"])
    ],
    targets: [
        .target(
            name: "RighterKit",
            dependencies: ["RighterKitFFI"],
            path: "Sources/RighterKit"
        ),
        .binaryTarget(
            name: "RighterKitFFI",
            path: "RighterKitFFI.xcframework"
        )
    ]
)
