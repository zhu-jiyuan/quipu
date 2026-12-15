// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "QuipuCLI",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "quipu", targets: ["quipu"]),
    ],
    dependencies: [
        .package(path: "../../packages/core-swift"),
    ],
    targets: [
        .target(
            name: "QuipuCommands",
            dependencies: [.product(name: "TodoCore", package: "core-swift")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "quipu",
            dependencies: ["QuipuCommands", .product(name: "TodoCore", package: "core-swift")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "QuipuCommandsTests",
            dependencies: ["QuipuCommands", .product(name: "TodoCore", package: "core-swift")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
