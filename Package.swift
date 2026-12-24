// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Chama",
    platforms: [.macOS(.v15)],
    dependencies: [
        // Natural speech on this Mac (Apache 2.0). Only its speech part, without its prebuilt binary.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8", traits: ["TTS"])
    ],
    targets: [
        .executableTarget(name: "Chama", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")], path: "src",
                          swiftSettings: [.swiftLanguageMode(.v5)])
    ]
)
