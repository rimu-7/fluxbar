// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Auvylet",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "ClipCore", targets: ["ClipCore"]),
        .library(name: "NetCore", targets: ["NetCore"]),
        .library(name: "PowerCore", targets: ["PowerCore"]),
        .executable(name: "Auvylet", targets: ["Auvylet"]),
        .executable(name: "auvylet-cli", targets: ["auvylet-cli"]),
        .executable(name: "clip", targets: ["clip"]),
        .executable(name: "auvylet-browser-host", targets: ["BrowserMediaHost"])
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "6.29.0"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", exact: "1.5.0")
    ],
    targets: [
        .target(name: "BrowserMediaProtocol", path: "Sources/BrowserMediaProtocol"),
        .executableTarget(name: "BrowserMediaHost", dependencies: ["BrowserMediaProtocol"], path: "Sources/BrowserMediaHost"),
        .testTarget(name: "BrowserMediaProtocolTests", dependencies: ["BrowserMediaProtocol"], path: "Tests/BrowserMediaProtocolTests"),
        .target(
            name: "ClipCore",
            dependencies: [
                .product(name: "GRDB", package: "GRDB.swift")
            ],
            path: "Sources/ClipCore"
        ),
        .target(
            name: "NetCore",
            dependencies: [
                .product(name: "GRDB", package: "GRDB.swift")
            ],
            path: "Sources/NetCore"
        ),
        .target(
            name: "PowerCore",
            dependencies: [],
            path: "Sources/PowerCore"
        ),
        .executableTarget(
            name: "Auvylet",
            dependencies: [
                "ClipCore",
                "NetCore",
                "PowerCore"
            ],
            path: "Sources/Auvylet"
        ),
        .executableTarget(
            name: "auvylet-cli",
            dependencies: [
                "ClipCore",
                "PowerCore",
                "NetCore",
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ],
            path: "Sources/AuvyletCLI"
        ),
        .executableTarget(
            name: "com.fluxbar.powerd",
            dependencies: [
                "PowerCore"
            ],
            path: "Sources/PowerDaemon"
        ),
        .executableTarget(
            name: "clip",
            dependencies: [
                "ClipCore",
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ],
            path: "Sources/clip"
        ),
        .testTarget(
            name: "ClipCoreTests",
            dependencies: [
                "ClipCore"
            ],
            path: "Tests/ClipCoreTests"
        ),
        .testTarget(
            name: "AuvyletTests",
            dependencies: ["Auvylet"],
            path: "Tests/AuvyletTests"
        ),
        .testTarget(
            name: "NetCoreTests",
            dependencies: [
                "NetCore"
            ],
            path: "Tests/NetCoreTests"
        ),
        .testTarget(
            name: "PowerCoreTests",
            dependencies: [
                "PowerCore"
            ],
            path: "Tests/PowerCoreTests"
        )
    ]
)
