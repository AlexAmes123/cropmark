// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Cropmark",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "CropmarkCore",
            targets: ["CropmarkCore"]
        ),
        .executable(
            name: "CropmarkApp",
            targets: ["CropmarkApp"]
        )
    ],
    targets: [
        .target(
            name: "CropmarkCore",
            path: "Sources/CropmarkCore"
        ),
        .executableTarget(
            name: "CropmarkApp",
            dependencies: ["CropmarkCore"],
            path: "Sources/CropmarkApp"
        ),
        .testTarget(
            name: "CropmarkCoreTests",
            dependencies: ["CropmarkCore"],
            path: "Tests/CropmarkCoreTests"
        )
    ]
)
