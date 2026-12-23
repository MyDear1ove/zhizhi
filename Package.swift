// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ZhiZhi",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ZhiZhiCore", targets: ["ZhiZhiCore"]),
        .executable(name: "ZhiZhi", targets: ["ZhiZhi"]),
    ],
    targets: [
        .target(
            name: "ZhiZhiCore",
            path: "Sources/ZhiZhiCore",
            linkerSettings: [.linkedLibrary("z")]
        ),
        .executableTarget(
            name: "ZhiZhi",
            dependencies: ["ZhiZhiCore"],
            path: "Sources/ZhiZhi"
        ),
        .executableTarget(
            name: "ZhiZhiTests",
            dependencies: ["ZhiZhiCore"],
            path: "Tests/ZhiZhiTests"
        ),
    ]
)
