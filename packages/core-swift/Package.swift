// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "core-swift",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "TodoCore", targets: ["TodoCore"]),
    ],
    targets: [
        .target(
            name: "TodoCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "TodoCoreTests",
            dependencies: ["TodoCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
