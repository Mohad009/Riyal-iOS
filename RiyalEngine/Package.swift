// swift-tools-version: 6.0
// The Riyal engine: pure Swift, no UIKit or SwiftUI, so it builds and tests on Linux and
// Windows as well as on iOS. Ported file by file from the Android app's Kotlin engine.
import PackageDescription

let package = Package(
    name: "RiyalEngine",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "RiyalEngine", targets: ["RiyalEngine"]),
    ],
    targets: [
        .target(name: "RiyalEngine"),
        // Parity/ is the corpus Android's engine wrote (tools/parity); read from source.
        .testTarget(name: "RiyalEngineTests", dependencies: ["RiyalEngine"], exclude: ["Parity"]),
    ]
)
