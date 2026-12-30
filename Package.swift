// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Wattly",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14),
        // Only WattlyLinkKit is built for iOS (by the iPhone app in mobile/ios).
        .iOS(.v17),
    ],
    products: [
        .library(name: "SMCKit", targets: ["SMCKit"]),
        .library(name: "BatteryKit", targets: ["BatteryKit"]),
        .library(name: "USBKit", targets: ["USBKit"]),
        .library(name: "WattlyKit", targets: ["WattlyKit"]),
        .library(name: "WattlyLinkKit", targets: ["WattlyLinkKit"]),
        // SPM product is "WattlyApp" to avoid a case-insensitive filesystem
        // collision with the "wattly" CLI binary. The shipped .app bundle is
        // still named "Wattly" (set in project.yml), independent of this name.
        .executable(name: "WattlyApp", targets: ["WattlyApp"]),
        .executable(name: "wattly", targets: ["wattly"]),
        .executable(name: "WattlyHelper", targets: ["WattlyHelper"]),
        .executable(name: "WattlyWidget", targets: ["WattlyWidget"]),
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

        // USB-C cable & port capability reading (IORegistry + system_profiler).
        // Fully unprivileged — no root, no helper.
        .target(
            name: "USBKit",
            dependencies: ["CIOKit"],
            path: "Sources/USBKit",
            resources: [.process("Resources")]
        ),

        // Core logic: hardware detection, control service, XPC protocol + client
        .target(
            name: "WattlyKit",
            dependencies: ["SMCKit", "BatteryKit", "CIOKit", "USBKit"],
            path: "Sources/WattlyKit"
        ),

        // Mac ⇄ iPhone link: shared snapshot model + Bonjour server/client.
        // Pure Foundation/Network, so it builds for both macOS and iOS.
        .target(
            name: "WattlyLinkKit",
            path: "Sources/WattlyLinkKit"
        ),

        // Main menu bar app (SwiftUI)
        .executableTarget(
            name: "WattlyApp",
            dependencies: ["WattlyKit", "USBKit", "WattlyLinkKit"],
            path: "Sources/Wattly",
            resources: [.process("Resources")]
        ),

        // Privileged helper daemon (runs as root via launchd)
        .executableTarget(
            name: "WattlyHelper",
            dependencies: ["WattlyKit"],
            path: "Sources/WattlyHelper",
            linkerSettings: [
                // SMJobBless requires both the helper Info.plist and the launchd
                // job plist to be embedded in the binary.
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Resources/WattlyHelper-Info.plist",
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__launchd_plist",
                    "-Xlinker", "Resources/tw.wattly.helper.plist",
                ]),
            ]
        ),

        // CLI prototype for feasibility testing
        .executableTarget(
            name: "wattly",
            dependencies: ["WattlyKit", "USBKit"],
            path: "Sources/WattlyCLI"
        ),

        // WidgetKit extension for desktop widgets
        .executableTarget(
            name: "WattlyWidget",
            dependencies: ["WattlyKit"],
            path: "Sources/WattlyWidget",
            resources: [.process("Resources")]
        ),

        // Unit tests for the typed SMC data decoder (pure, no hardware).
        .testTarget(
            name: "SMCKitTests",
            dependencies: ["SMCKit"],
            path: "Tests/SMCKitTests"
        ),

        // Unit tests for pure fan policy logic (curve engine, safety guard).
        .testTarget(
            name: "WattlyKitTests",
            dependencies: ["WattlyKit"],
            path: "Tests/WattlyKitTests"
        ),

        // Unit tests for the fan controller against a mock SMC backend.
        .testTarget(
            name: "BatteryKitTests",
            dependencies: ["BatteryKit", "SMCKit"],
            path: "Tests/BatteryKitTests"
        ),

        // Unit tests for the Mac ⇄ iPhone wire format.
        .testTarget(
            name: "WattlyLinkKitTests",
            dependencies: ["WattlyLinkKit"],
            path: "Tests/WattlyLinkKitTests"
        ),

        // Unit tests for USB-C capability parsing & summarizing (fixture-driven).
        .testTarget(
            name: "USBKitTests",
            dependencies: ["USBKit"],
            path: "Tests/USBKitTests",
            resources: [.process("Fixtures")]
        ),
    ]
)
