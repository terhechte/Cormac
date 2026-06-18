// swift-tools-version: 6.2

import PackageDescription

let useLocalVikerKit = Context.environment["CORMAC_USE_LOCAL_VIKERKIT"] == "1"
let vikerKitDependency: Package.Dependency = useLocalVikerKit
    ? .package(path: "/Users/terhechte/Developer/Rust/Righter/swift/VikerKit")
    : .package(url: "https://github.com/terhechte/VikerKit.git", from: "0.1.11")

let package = Package(
    name: "Cormac",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(name: "Cormac", targets: ["Cormac"]),
        .executable(name: "CormacAgentHook", targets: ["CormacAgentHook"]),
        .executable(name: "CormacDesignSystemPreview", targets: ["CormacDesignSystemPreview"]),
        .library(name: "CormacVimBindings", targets: ["CormacVimBindings"]),
        .library(name: "GridLinked", targets: ["GridLinked"]),
        .library(name: "CormacAI", targets: ["CormacAI"]),
        .library(name: "CormacGitDiff", targets: ["CormacGitDiff"]),
        .library(name: "CormacWorkspaceUI", targets: ["CormacWorkspaceUI"]),
        .library(name: "CormacDesignSystem", targets: ["CormacDesignSystem"]),
        .library(name: "CormacPreviewCatalogs", targets: ["CormacPreviewCatalogs"]),
        .library(name: "CormacACP", targets: ["CormacACP"]),
        .library(name: "ConversationView", targets: ["ConversationView"]),
    ],
    dependencies: [
        // SharpAI forks used by SwiftLM for native MLX inference.
        .package(url: "https://github.com/SharpAI/mlx-swift.git", branch: "main"),
        .package(url: "https://github.com/SharpAI/mlx-swift-lm.git", branch: "main"),
        // Hugging Face tokenizers + model download/cache support.
        .package(url: "https://github.com/huggingface/swift-transformers", .upToNextMinor(from: "1.2.0")),
        // Agent Client Protocol runtime and registry support.
        .package(url: "https://github.com/wiedymi/swift-acp.git", branch: "main"),
        // SwiftUI markdown renderer used by the portable conversation UI.
        .package(url: "https://github.com/gonzalezreal/swift-markdown-ui", from: "2.0.0"),
        // Rust-backed editor engine and AppKit editor component.
        vikerKitDependency,
    ],
    targets: [
        .executableTarget(
            name: "Cormac",
            dependencies: [
                "GhosttyKit",
                "GridLinked",
                "CormacAI",
                "CormacGitDiff",
                "CormacWorkspaceUI",
                "CormacDesignSystem",
                "CormacACP",
                "ConversationView",
                "CormacVimBindings",
                .product(name: "VikerKit", package: "VikerKit"),
            ],
            resources: [
                .process("Resources/Themes"),
            ],
            linkerSettings: [
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("UserNotifications"),
                .linkedLibrary("git2"),
                .linkedLibrary("c++"),
                .unsafeFlags(["-L/opt/homebrew/opt/libgit2/lib"]),
            ]
        ),
        .executableTarget(
            name: "CormacAgentHook"
        ),
        .target(
            name: "CormacAI",
            dependencies: [
                .product(name: "Hub", package: "swift-transformers"),
                .product(name: "Tokenizers", package: "swift-transformers"),
                .product(name: "MLX", package: "mlx-swift"),
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "MLXHuggingFace", package: "mlx-swift-lm"),
            ]
        ),
        .target(
            name: "GridLinked"
        ),
        .target(
            name: "CormacDesignSystem"
        ),
        .executableTarget(
            name: "CormacDesignSystemPreview",
            dependencies: ["CormacDesignSystem"]
        ),
        .target(
            name: "CormacGitDiff",
            dependencies: [
                "CormacDesignSystem",
                "CormacVimBindings",
                .product(name: "VikerKit", package: "VikerKit"),
            ],
            exclude: ["LICENSE.gitdiff"]
        ),
        .target(
            name: "CormacWorkspaceUI"
        ),
        .target(
            name: "CormacPreviewCatalogs",
            dependencies: ["CormacDesignSystem", "ConversationView", "CormacACP"]
        ),
        .target(
            name: "CormacACP",
            dependencies: [
                "CormacWorkspaceUI",
                "CormacVimBindings",
                "ConversationView",
                .product(name: "ACP", package: "swift-acp"),
                .product(name: "ACPModel", package: "swift-acp"),
                .product(name: "ACPRegistry", package: "swift-acp"),
            ]
        ),
        .target(
            name: "ConversationView",
            dependencies: [
                "CormacDesignSystem",
                .product(name: "MarkdownUI", package: "swift-markdown-ui"),
                .product(name: "VikerKit", package: "VikerKit"),
            ]
        ),
        .target(
            name: "CormacVimBindings",
            exclude: ["README.md"]
        ),
        .binaryTarget(
            name: "GhosttyKit",
            path: "Vendor/ghostty/macos/GhosttyKit.xcframework"
        ),
        .testTarget(
            name: "CormacACPTests",
            dependencies: ["CormacACP"]
        ),
        .testTarget(
            name: "ConversationViewTests",
            dependencies: ["ConversationView"]
        ),
        .testTarget(
            name: "CormacAITests",
            dependencies: ["CormacAI"]
        ),
        .testTarget(
            name: "CormacVimBindingsTests",
            dependencies: ["CormacVimBindings"]
        ),
        .testTarget(
            name: "CormacDesignSystemTests",
            dependencies: ["CormacDesignSystem"]
        ),
        .testTarget(
            name: "GridLinkedTests",
            dependencies: ["GridLinked"]
        ),
    ]
)
