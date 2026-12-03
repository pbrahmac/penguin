// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Penguin",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        .executable(name: "Penguin", targets: ["Penguin"]),
        .library(name: "PenguinCore", targets: ["PenguinCore"])
    ],
    targets: [
        .target(
            name: "PenguinCore",
            path: "Sources/PenguinCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "Penguin",
            dependencies: ["PenguinCore"],
            path: "Sources/Penguin",
            resources: [
                .process("Resources")
            ]
        ),
        .executableTarget(
            name: "FakeYtDlp",
            path: "Tests/FakeYtDlp"
        ),
        .testTarget(
            name: "PenguinCoreTests",
            dependencies: ["PenguinCore"],
            path: "Tests/PenguinCoreTests",
            resources: [
                .copy("Fixtures")
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
