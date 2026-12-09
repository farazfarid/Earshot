// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Earshot",
    defaultLocalization: "en",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "Earshot", targets: ["Earshot"]),
        .executable(name: "eartool", targets: ["eartool"]),
    ],
    targets: [
        .target(
            name: "CRNNoise",
            path: "Sources/CRNNoise",
            exclude: ["COPYING"],
            cSettings: [
                .define("USE_WEIGHTS_FILE"),
                .headerSearchPath("."),
                .unsafeFlags(["-O3", "-Wno-#warnings", "-Wno-unused-function", "-Wno-unused-variable", "-Wno-shorten-64-to-32"]),
            ]
        ),
        .target(
            name: "CEarshotDSP",
            dependencies: ["CRNNoise"],
            path: "Sources/CEarshotDSP",
            cSettings: [.unsafeFlags(["-O3", "-ffast-math", "-fno-finite-math-only"])]
        ),
        .target(name: "EarshotCore", dependencies: ["CEarshotDSP"], path: "Sources/EarshotCore"),
        .executableTarget(name: "Earshot", dependencies: ["EarshotCore"], path: "Sources/Earshot"),
        .executableTarget(name: "eartool", dependencies: ["EarshotCore"], path: "Sources/eartool"),
        .testTarget(name: "EarshotCoreTests", dependencies: ["EarshotCore"], path: "Tests/EarshotCoreTests"),
    ]
)
