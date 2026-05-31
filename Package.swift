// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Sat",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Sat", targets: ["Sat"])
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "6.29.0")
    ],
    targets: [
        .executableTarget(
            name: "Sat",
            dependencies: [
                .product(name: "GRDB", package: "GRDB.swift")
            ],
            path: "Sources/Sat",
            swiftSettings: [
                .enableExperimentalFeature("StrictConcurrency")
            ]
        ),
        .testTarget(
            name: "SatTests",
            dependencies: ["Sat"],
            path: "Tests/SatTests"
        )
    ]
)
