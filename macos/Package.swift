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
    targets: [
        .executableTarget(
            name: "SubPulse",
            path: "Sources/SubPulse"
        )
    ]
)
