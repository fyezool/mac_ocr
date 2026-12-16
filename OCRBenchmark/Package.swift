// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OCRBenchmark",
    platforms: [
        .macOS(.v15)
    ],
    targets: [
        .executableTarget(
            name: "OCRBenchmark",
            dependencies: ["OCRCore"]
        ),
        .target(
            name: "OCRCore",
            dependencies: [],
            // Swift 6 language mode (strict concurrency) in both the package
            // and the app target — the shared files compile identically in
            // both, and `VisionGate`/`ServerManager` carry the `@unchecked
            // Sendable` annotations their synchronization justifies.
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "OCRCoreTests",
            dependencies: ["OCRCore"]
        ),
    ]
)
