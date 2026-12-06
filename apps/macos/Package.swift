// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Quipu",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Quipu", targets: ["Quipu"]),
    ],
    dependencies: [
        .package(path: "../../packages/core-swift"),
    ],
    targets: [
        .executableTarget(
            name: "Quipu",
            dependencies: [.product(name: "TodoCore", package: "core-swift")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
