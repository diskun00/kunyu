// swift-tools-version: 6.2
// Builds the Apple Silicon half of Kunyu; build.sh compiles the Intel half without FluidAudio.
import PackageDescription

let package = Package(
    name: "Kunyu",
    platforms: [.macOS(.v15)],
    dependencies: [
        // traits: [] leaves out text-to-speech, diarization and the only prebuilt binary.
        // Pinned exactly: re-check for network use before updating (local mode promises privacy).
        .package(url: "https://github.com/FluidInference/FluidAudio", exact: "0.18.8", traits: []),
        .package(url: "https://github.com/soniqo/speech-swift", revision: "e2fbb6d3de66ab5cb60440608ce1567e12778e87"),
        // build.sh compiles this package's GPU kernels; retest local models after updating.
        .package(url: "https://github.com/ml-explore/mlx-swift", exact: "0.31.6"),
    ],
    targets: [
        .executableTarget(name: "Kunyu", dependencies: [.product(name: "FluidAudio", package: "FluidAudio"),
                                                  .product(name: "Qwen3ASR", package: "speech-swift"),
                                                  .product(name: "MLX", package: "mlx-swift")],
                          path: "Sources", swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
