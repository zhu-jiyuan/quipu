// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TodoWithMe",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "TodoWithMe", targets: ["TodoWithMe"]),
    ],
    dependencies: [
        .package(path: "../../packages/core-swift"),
    ],
    targets: [
        .executableTarget(
            name: "TodoWithMe",
            dependencies: [.product(name: "TodoCore", package: "core-swift")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
