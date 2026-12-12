// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SubPulseCore",
    platforms: [
        .macOS(.v13),
        .iOS(.v15)
    ],
    products: [
        .library(
            name: "SubPulseCore",
            targets: ["SubPulseCore"]
        )
    ],
    targets: [
        .target(
            name: "SubPulseCore",
            path: "Sources/SubPulseCore"
        ),
        .executableTarget(
            name: "SubPulseCoreTestsRunner",
            dependencies: ["SubPulseCore"],
            path: "Tests/SubPulseCoreTestsRunner"
        )
    ]
)
