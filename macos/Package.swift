// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SubPulse",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "SubPulse", targets: ["SubPulse"])
    ],
    dependencies: [
        .package(path: "../shared/SubPulseCore")
    ],
    targets: [
        .executableTarget(
            name: "SubPulse",
            dependencies: [
                .product(name: "SubPulseCore", package: "SubPulseCore")
            ],
            path: "Sources/SubPulse"
        )
    ]
)
