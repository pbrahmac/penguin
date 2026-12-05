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
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.1")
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
            dependencies: [
                "PenguinCore",
                .product(name: "Sparkle", package: "Sparkle")
            ],
            path: "Sources/Penguin",
            resources: [
                .process("Resources")
            ],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])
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
