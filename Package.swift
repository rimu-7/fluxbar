// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "FluxBar",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "ClipCore", targets: ["ClipCore"]),
        .library(name: "NetCore", targets: ["NetCore"]),
        .library(name: "PowerCore", targets: ["PowerCore"]),
        .executable(name: "FluxBar", targets: ["FluxBar"]),
        .executable(name: "flux", targets: ["flux"]),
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
            name: "FluxBar",
            dependencies: [
                "ClipCore",
                "NetCore",
                "PowerCore"
            ],
            path: "Sources/FluxBar"
        ),
        .executableTarget(
            name: "flux",
            dependencies: [
                "ClipCore",
                "PowerCore",
                "NetCore",
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ],
            path: "Sources/flux"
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
            name: "FluxBarTests",
            dependencies: ["FluxBar"],
            path: "Tests/FluxBarTests"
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
