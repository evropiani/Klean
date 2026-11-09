// swift-tools-version:5.9
//
// This package exists so the pure-Swift sorting logic in Klean/Core can be
// built and unit-tested on any machine with `swift test` — no Xcode or
// simulator required. The iOS app itself is built from Klean.xcodeproj, which
// compiles the very same files as part of the app target.

import PackageDescription

let package = Package(
    name: "KleanCore",
    products: [
        .library(name: "KleanCore", targets: ["KleanCore"]),
    ],
    targets: [
        .target(name: "KleanCore", path: "Klean/Core"),
        .testTarget(
            name: "KleanCoreTests",
            dependencies: ["KleanCore"],
            path: "Tests/KleanCoreTests"
        ),
    ]
)
