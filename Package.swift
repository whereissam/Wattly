// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Aidente",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(name: "SMCKit", targets: ["SMCKit"]),
        .library(name: "BatteryKit", targets: ["BatteryKit"]),
        .library(name: "AidenteKit", targets: ["AidenteKit"]),
        .executable(name: "Aidente", targets: ["Aidente"]),
        .executable(name: "aidente-cli", targets: ["aidente-cli"]),
        .executable(name: "AidenteHelper", targets: ["AidenteHelper"]),
        .executable(name: "AidenteWidget", targets: ["AidenteWidget"]),
    ],
    dependencies: [],
    targets: [
        // IOKit system framework bridge for Xcode compatibility.
        // Xcode's SPM integration doesn't always resolve `import IOKit` for
        // system frameworks. This target provides `import CIOKit` instead.
        .systemLibrary(
            name: "CIOKit",
            path: "Sources/CIOKit"
        ),

        // C header + Rust static library for AppleSMC IOKit calls.
        // Build the Rust library first: cd rust/smc && cargo build --release
        .target(
            name: "CSMCKit",
            path: "Sources/CSMCKit",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .unsafeFlags(["-L", "rust/smc/target/release"]),
                .linkedLibrary("smc_rust"),
            ]
        ),

        // Swift overlay for CSMCKit
        .target(
            name: "SMCKit",
            dependencies: ["CSMCKit", "CIOKit"],
            path: "Sources/SMCKit"
        ),

        // Battery reading via IOKit (IOPowerSources + IORegistry)
        .target(
            name: "BatteryKit",
            dependencies: ["SMCKit", "CIOKit"],
            path: "Sources/BatteryKit"
        ),

        // Core logic: hardware detection, control service, XPC protocol + client
        .target(
            name: "AidenteKit",
            dependencies: ["SMCKit", "BatteryKit", "CIOKit"],
            path: "Sources/AidenteKit"
        ),

        // Main menu bar app (SwiftUI)
        .executableTarget(
            name: "Aidente",
            dependencies: ["AidenteKit"],
            path: "Sources/Aidente",
            resources: [.process("Resources")]
        ),

        // Privileged helper daemon (runs as root via launchd)
        .executableTarget(
            name: "AidenteHelper",
            dependencies: ["AidenteKit"],
            path: "Sources/AidenteHelper",
            linkerSettings: [
                // SMJobBless requires both the helper Info.plist and the launchd
                // job plist to be embedded in the binary.
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Resources/AidenteHelper-Info.plist",
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__launchd_plist",
                    "-Xlinker", "Resources/tw.aidente.helper.plist",
                ]),
            ]
        ),

        // CLI prototype for feasibility testing
        .executableTarget(
            name: "aidente-cli",
            dependencies: ["AidenteKit"],
            path: "Sources/aidente-cli"
        ),

        // WidgetKit extension for desktop widgets
        .executableTarget(
            name: "AidenteWidget",
            dependencies: ["AidenteKit"],
            path: "Sources/AidenteWidget"
        ),

        // Unit tests for the typed SMC data decoder (pure, no hardware).
        .testTarget(
            name: "SMCKitTests",
            dependencies: ["SMCKit"],
            path: "Tests/SMCKitTests"
        ),

        // Unit tests for pure fan policy logic (curve engine, safety guard).
        .testTarget(
            name: "AidenteKitTests",
            dependencies: ["AidenteKit"],
            path: "Tests/AidenteKitTests"
        ),

        // Unit tests for the fan controller against a mock SMC backend.
        .testTarget(
            name: "BatteryKitTests",
            dependencies: ["BatteryKit", "SMCKit"],
            path: "Tests/BatteryKitTests"
        ),
    ]
)
