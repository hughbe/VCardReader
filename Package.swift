// swift-tools-version:5.9
// Swift 5.9 and 5.10 build with this manifest. Swift 6 and later use Package@swift-6.0.swift, which is the same but
// builds in the Swift 6 language mode: keep the two in step.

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
    ]
)
