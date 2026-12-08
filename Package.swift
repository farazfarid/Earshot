// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PulseForMac",
    defaultLocalization: "en",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "PulseForMac", targets: ["PulseForMac"]),
        .executable(name: "pulsetool", targets: ["pulsetool"]),
    ],
    targets: [
        .target(
            name: "CRNNoise",
            path: "Sources/CRNNoise",
            exclude: ["COPYING"],
            cSettings: [
                .define("USE_WEIGHTS_FILE"),
                .headerSearchPath("."),
                .unsafeFlags(["-O3", "-Wno-#warnings", "-Wno-unused-function", "-Wno-unused-variable"]),
            ]
        ),
        .target(
            name: "CPulseDSP",
            dependencies: ["CRNNoise"],
            path: "Sources/CPulseDSP",
            cSettings: [.unsafeFlags(["-O3", "-ffast-math", "-fno-finite-math-only"])]
        ),
        .target(name: "PulseCore", dependencies: ["CPulseDSP"], path: "Sources/PulseCore"),
        .executableTarget(name: "PulseForMac", dependencies: ["PulseCore"], path: "Sources/PulseForMac"),
        .executableTarget(name: "pulsetool", dependencies: ["PulseCore"], path: "Sources/pulsetool"),
        .testTarget(name: "PulseCoreTests", dependencies: ["PulseCore"], path: "Tests/PulseCoreTests"),
    ]
)
