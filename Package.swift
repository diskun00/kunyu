// swift-tools-version: 6.2
// Builds the Apple Silicon half of Kunyu; build.sh compiles the Intel half without FluidAudio.
import PackageDescription

let package = Package(
    name: "Kunyu",
    platforms: [.macOS(.v14)],
    dependencies: [
        // traits: [] leaves out text-to-speech, diarization and the only prebuilt binary.
        // Pinned exactly: re-check for network use before updating (local mode promises privacy).
        .package(url: "https://github.com/FluidInference/FluidAudio", exact: "0.18.8", traits: []),
    ],
    targets: [
        .executableTarget(name: "Kunyu", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")],
                          path: "Sources", swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
