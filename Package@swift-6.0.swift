// swift-tools-version:6.0
// Swift 6 and later build with this manifest, in the Swift 6 language mode. Swift 5.9 and 5.10 use Package.swift, which
// is the same apart from the language mode: keep the two in step.

import PackageDescription

let package = Package(
    name: "VCardReader",
    products: [
        .library(name: "VCardReader", targets: ["VCardReader"]),
    ],
    dependencies: [
        .package(url: "https://github.com/hughbe/CodePages", from: "1.0.1"),
    ],
    targets: [
        .target(name: "VCardReader", dependencies: ["CodePages"]),
        .testTarget(name: "VCardReaderTests", dependencies: ["VCardReader"]),
    ],
    swiftLanguageModes: [.v6]
)
