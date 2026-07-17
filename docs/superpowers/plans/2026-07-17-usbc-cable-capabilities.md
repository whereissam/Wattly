# USB-C Cable Capabilities Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a **Connections** tab to Wattly that describes, in plain English, what each connected USB-C cable and device can do (charging power, data speed, Thunderbolt/USB4, video, e-marker).

**Architecture:** A new unprivileged `USBKit` Swift package target reads the IORegistry (`AppleHPMInterface` + `IOPortFeaturePowerSource`) and `system_profiler -json`, correlates them by built-in port number, and produces `Sendable` `USBPortStatus` snapshots. A pure `CapabilitySummarizer` turns capabilities into English. `AppViewModel` publishes the snapshot; a new `ConnectionsView` renders one card per port.

**Tech Stack:** Swift 6 (strict concurrency), SwiftUI, IOKit (via `CIOKit`), `system_profiler`, XCTest.

## Global Constraints

- swift-tools-version 6.0; macOS 14+ deployment target.
- **Unprivileged only** — no root, no privileged helper, no new entitlements. IORegistry + `system_profiler` reads only.
- **Graceful degradation** — a missing registry key becomes `nil` / `.unknown`, never a crash or a guess.
- Swift 6 strict concurrency: all snapshot types are `Sendable`; lock/handle-holding types are value types or `@unchecked Sendable`.
- Layering: `CIOKit → USBKit → WattlyKit → (WattlyApp / wattly CLI)`. `WattlyKit` gains a dependency on `USBKit`; app and CLI `import USBKit` explicitly where they reference its types.
- Follow existing conventions: views reach data through `AppViewModel`; `AppViewModel` is `@MainActor` and self-constructs its dependencies (as `reader`/`monitor` do).

---

### Task 1: USBKit target + domain models

Creates the target, wires it into the package, and defines the `Sendable` model types with their computed display helpers.

**Files:**
- Modify: `Package.swift` (add `USBKit` target, `USBKitTests` test target, `USBKit` product library, and `USBKit` dep on `WattlyKit`)
- Create: `Sources/USBKit/USBModels.swift`
- Test: `Tests/USBKitTests/USBModelsTests.swift`

**Interfaces:**
- Produces:
  - `USBPortStatus(portNumber: Int, name: String, plugOrientation: Int, connectionActive: Bool, cable: CableCapability?, device: ConnectedDevice?)` — `Sendable, Identifiable` (`id == portNumber`).
  - `CableCapability(maxPowerWatts: Int?, pdProfiles: [PowerProfile], dataSpeed: DataSpeed, supportsThunderbolt: Bool, supportsDisplayPort: Bool, hasEMarker: Bool, isOptical: Bool)` — `Sendable`.
  - `PowerProfile(voltageMillivolts: Int, currentMilliamps: Int)` with `var watts: Int` — `Sendable`.
  - `enum DataSpeed { case usb2, usb5Gbps, usb10Gbps, thunderbolt40, thunderbolt120, unknown }` with `var displayName: String` — `Sendable`.
  - `ConnectedDevice(name: String, vendor: String?, negotiatedSpeed: String?)` — `Sendable`.

- [ ] **Step 1: Add the target to `Package.swift`**

Add a library product after the `WattlyKit` product (line ~13):

```swift
        .library(name: "USBKit", targets: ["USBKit"]),
```

Add the target after the `BatteryKit` target block (after line ~57):

```swift
        // USB-C cable & port capability reading (IORegistry + system_profiler).
        // Fully unprivileged — no root, no helper.
        .target(
            name: "USBKit",
            dependencies: ["CIOKit"],
            path: "Sources/USBKit"
        ),
```

Add `"USBKit"` to the `WattlyKit` target's `dependencies` array (line ~62) so it becomes:

```swift
            dependencies: ["SMCKit", "BatteryKit", "CIOKit", "USBKit"],
```

Add a test target after the `BatteryKitTests` block (after line ~128):

```swift
        // Unit tests for USB-C capability parsing & summarizing (fixture-driven).
        .testTarget(
            name: "USBKitTests",
            dependencies: ["USBKit"],
            path: "Tests/USBKitTests",
            resources: [.process("Fixtures")]
        ),
```

- [ ] **Step 2: Write the failing test**

Create `Tests/USBKitTests/USBModelsTests.swift`:

```swift
import XCTest
@testable import USBKit

final class USBModelsTests: XCTestCase {
    func testPowerProfileWattsRoundsToWholeWatts() {
        // 20 V * 5 A = 100 W. Stored as mV * mA / 1_000_000.
        let profile = PowerProfile(voltageMillivolts: 20_000, currentMilliamps: 5_000)
        XCTAssertEqual(profile.watts, 100)
    }

    func testDataSpeedDisplayNames() {
        XCTAssertEqual(DataSpeed.usb2.displayName, "USB 2.0 (480 Mbps)")
        XCTAssertEqual(DataSpeed.usb5Gbps.displayName, "5 Gbps")
        XCTAssertEqual(DataSpeed.usb10Gbps.displayName, "10 Gbps")
        XCTAssertEqual(DataSpeed.thunderbolt40.displayName, "Thunderbolt / USB4 (40 Gbps)")
        XCTAssertEqual(DataSpeed.thunderbolt120.displayName, "Thunderbolt 5 (up to 120 Gbps)")
        XCTAssertEqual(DataSpeed.unknown.displayName, "Unknown")
    }

    func testPortStatusIdentifiableUsesPortNumber() {
        let status = USBPortStatus(portNumber: 3, name: "Port-USB-C@3",
                                   plugOrientation: 0, connectionActive: false,
                                   cable: nil, device: nil)
        XCTAssertEqual(status.id, 3)
    }
}
```

- [ ] **Step 3: Run test to verify it fails**

Run: `swift test --filter USBModelsTests`
Expected: FAIL — `USBKit` / model types not defined (compile error).

- [ ] **Step 4: Write the models**

Create `Sources/USBKit/USBModels.swift`:

```swift
import Foundation

/// One physical USB-C port and whatever is currently plugged into it.
public struct USBPortStatus: Sendable, Identifiable {
    public let portNumber: Int
    public let name: String
    public let plugOrientation: Int
    public let connectionActive: Bool
    /// Capability of the connected cable, or `nil` when nothing is plugged in.
    public let cable: CableCapability?
    /// Connected device identity, or `nil` for cable-only / charger connections.
    public let device: ConnectedDevice?

    public var id: Int { portNumber }

    public init(portNumber: Int, name: String, plugOrientation: Int,
                connectionActive: Bool, cable: CableCapability?, device: ConnectedDevice?) {
        self.portNumber = portNumber
        self.name = name
        self.plugOrientation = plugOrientation
        self.connectionActive = connectionActive
        self.cable = cable
        self.device = device
    }
}

/// What a connected USB-C cable can carry.
public struct CableCapability: Sendable {
    /// Max charging power in watts from the port's PD profiles; `nil` when unreadable.
    public let maxPowerWatts: Int?
    public let pdProfiles: [PowerProfile]
    public let dataSpeed: DataSpeed
    public let supportsThunderbolt: Bool
    public let supportsDisplayPort: Bool
    /// True when the cable carries an e-marker identification chip (`ActiveCable`).
    public let hasEMarker: Bool
    public let isOptical: Bool

    public init(maxPowerWatts: Int?, pdProfiles: [PowerProfile], dataSpeed: DataSpeed,
                supportsThunderbolt: Bool, supportsDisplayPort: Bool,
                hasEMarker: Bool, isOptical: Bool) {
        self.maxPowerWatts = maxPowerWatts
        self.pdProfiles = pdProfiles
        self.dataSpeed = dataSpeed
        self.supportsThunderbolt = supportsThunderbolt
        self.supportsDisplayPort = supportsDisplayPort
        self.hasEMarker = hasEMarker
        self.isOptical = isOptical
    }
}

/// A single USB Power Delivery profile (a fixed voltage/current the port advertises).
public struct PowerProfile: Sendable {
    public let voltageMillivolts: Int
    public let currentMilliamps: Int

    /// Whole watts (mV * mA / 1_000_000).
    public var watts: Int { voltageMillivolts * currentMilliamps / 1_000_000 }

    public init(voltageMillivolts: Int, currentMilliamps: Int) {
        self.voltageMillivolts = voltageMillivolts
        self.currentMilliamps = currentMilliamps
    }
}

/// Data speed a cable/port can move, in human terms.
public enum DataSpeed: Sendable {
    case usb2
    case usb5Gbps
    case usb10Gbps
    case thunderbolt40
    case thunderbolt120
    case unknown

    public var displayName: String {
        switch self {
        case .usb2: return "USB 2.0 (480 Mbps)"
        case .usb5Gbps: return "5 Gbps"
        case .usb10Gbps: return "10 Gbps"
        case .thunderbolt40: return "Thunderbolt / USB4 (40 Gbps)"
        case .thunderbolt120: return "Thunderbolt 5 (up to 120 Gbps)"
        case .unknown: return "Unknown"
        }
    }
}

/// Identity of a device connected through the cable.
public struct ConnectedDevice: Sendable {
    public let name: String
    public let vendor: String?
    public let negotiatedSpeed: String?

    public init(name: String, vendor: String?, negotiatedSpeed: String?) {
        self.name = name
        self.vendor = vendor
        self.negotiatedSpeed = negotiatedSpeed
    }
}
```

- [ ] **Step 5: Run test to verify it passes**

Run: `swift test --filter USBModelsTests`
Expected: PASS (3 tests).

- [ ] **Step 6: Commit**

```bash
git add Package.swift Sources/USBKit/USBModels.swift Tests/USBKitTests/USBModelsTests.swift
git commit -m "feat(usbkit): add USBKit target and domain models"
```

---

### Task 2: CapabilitySummarizer (pure plain-English)

The heart of the feature: deterministic capability → English. Pure, no I/O — the best-tested unit.

**Files:**
- Create: `Sources/USBKit/CapabilitySummarizer.swift`
- Test: `Tests/USBKitTests/CapabilitySummarizerTests.swift`

**Interfaces:**
- Consumes: `CableCapability`, `DataSpeed`, `PowerProfile` (Task 1).
- Produces: `enum CapabilitySummarizer { static func summarize(_ cable: CableCapability?) -> [String] }` — returns one plain-English line per sentence group; `[]`-safe.

- [ ] **Step 1: Write the failing test**

Create `Tests/USBKitTests/CapabilitySummarizerTests.swift`:

```swift
import XCTest
@testable import USBKit

final class CapabilitySummarizerTests: XCTestCase {
    func testFullThunderboltCable() {
        let cable = CableCapability(
            maxPowerWatts: 100,
            pdProfiles: [],
            dataSpeed: .usb10Gbps,
            supportsThunderbolt: true,
            supportsDisplayPort: true,
            hasEMarker: true,
            isOptical: false
        )
        XCTAssertEqual(CapabilitySummarizer.summarize(cable), [
            "This cable can charge at up to 100 W and move data at 10 Gbps.",
            "It supports Thunderbolt and video output over USB-C.",
        ])
    }

    func testChargeOnlyCable() {
        let cable = CableCapability(
            maxPowerWatts: 60,
            pdProfiles: [],
            dataSpeed: .usb2,
            supportsThunderbolt: false,
            supportsDisplayPort: false,
            hasEMarker: true,
            isOptical: false
        )
        XCTAssertEqual(CapabilitySummarizer.summarize(cable), [
            "This cable can charge at up to 60 W and move data at USB 2.0 (480 Mbps).",
        ])
    }

    func testNoEMarkerUnknownSpeed() {
        let cable = CableCapability(
            maxPowerWatts: 15,
            pdProfiles: [],
            dataSpeed: .unknown,
            supportsThunderbolt: false,
            supportsDisplayPort: false,
            hasEMarker: false,
            isOptical: false
        )
        XCTAssertEqual(CapabilitySummarizer.summarize(cable), [
            "This cable can charge at up to 15 W.",
            "It has no identification chip, so its data speed can't be read — it's likely a basic charge-only cable.",
        ])
    }

    func testNoCable() {
        XCTAssertEqual(CapabilitySummarizer.summarize(nil), [])
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter CapabilitySummarizerTests`
Expected: FAIL — `CapabilitySummarizer` not defined.

- [ ] **Step 3: Write the summarizer**

Create `Sources/USBKit/CapabilitySummarizer.swift`:

```swift
import Foundation

/// Turns a `CableCapability` into plain-English sentences for display.
/// Pure and deterministic — no I/O.
public enum CapabilitySummarizer {
    public static func summarize(_ cable: CableCapability?) -> [String] {
        guard let cable else { return [] }

        var lines: [String] = []

        // Sentence 1: charging (+ data when known).
        let power = cable.maxPowerWatts.map { "up to \($0) W" }
        if cable.dataSpeed != .unknown {
            let data = cable.dataSpeed.displayName
            if let power {
                lines.append("This cable can charge at \(power) and move data at \(data).")
            } else {
                lines.append("This cable moves data at \(data).")
            }
        } else if let power {
            lines.append("This cable can charge at \(power).")
        }

        // Sentence 2: capabilities or the no-e-marker caveat.
        if !cable.hasEMarker && cable.dataSpeed == .unknown {
            lines.append("It has no identification chip, so its data speed can't be read — it's likely a basic charge-only cable.")
        } else {
            var features: [String] = []
            if cable.supportsThunderbolt { features.append("Thunderbolt") }
            if cable.supportsDisplayPort { features.append("video output over USB-C") }
            if cable.isOptical { features.append("an optical link") }
            if !features.isEmpty {
                lines.append("It supports \(joinEnglish(features)).")
            }
        }

        return lines
    }

    /// Joins ["a"], ["a","b"], ["a","b","c"] as "a", "a and b", "a, b and c".
    private static func joinEnglish(_ items: [String]) -> String {
        switch items.count {
        case 0: return ""
        case 1: return items[0]
        case 2: return "\(items[0]) and \(items[1])"
        default:
            let head = items.dropLast().joined(separator: ", ")
            return "\(head) and \(items.last!)"
        }
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --filter CapabilitySummarizerTests`
Expected: PASS (4 tests).

- [ ] **Step 5: Commit**

```bash
git add Sources/USBKit/CapabilitySummarizer.swift Tests/USBKitTests/CapabilitySummarizerTests.swift
git commit -m "feat(usbkit): plain-English capability summarizer"
```

---

### Task 3: Registry node parsing (HPM + PowerSource → capability parts)

Parses the raw `[String: Any]` registry dictionaries into capability pieces. Fed inline dicts in tests (mirroring real values); real dicts arrive from the reader in Task 5.

**Files:**
- Create: `Sources/USBKit/USBRegistryParser.swift`
- Test: `Tests/USBKitTests/USBRegistryParserTests.swift`

**Interfaces:**
- Consumes: `PowerProfile` (Task 1).
- Produces:
  - `struct HPMPort { let portNumber: Int; let transports: [String]; let hasEMarker: Bool; let isOptical: Bool; let superSpeedActive: Bool; let connectionActive: Bool; let plugOrientation: Int; let name: String }`
  - `struct PortPower { let portNumber: Int; let maxPowerWatts: Int?; let profiles: [PowerProfile] }`
  - `enum USBRegistryParser { static func parseHPM(_ node: [String: Any]) -> HPMPort?; static func parsePowerSources(_ nodes: [[String: Any]]) -> [Int: PortPower] }`

Notes on real values (from captured fixtures): registry booleans arrive as `CFBoolean` (bridge to `Bool` or `NSNumber`); `TransportsSupported` is `["CC","USB2","USB3","CIO","DisplayPort"]`; port number is the integer after `@` in `Description` (`"Port-USB-C@1"`); `PowerSourceOptions` is an array of dicts with `"Max Current (mA)"`, `"Max Power (mW)"`, `"Voltage (mV)"`; the power-source node's port key is `ParentBuiltInPortNumber`.

- [ ] **Step 1: Write the failing test**

Create `Tests/USBKitTests/USBRegistryParserTests.swift`:

```swift
import XCTest
@testable import USBKit

final class USBRegistryParserTests: XCTestCase {
    private func hpmNode() -> [String: Any] {
        [
            "Description": "Port-USB-C@1",
            "ActiveCable": true,
            "OpticalCable": false,
            "IOAccessoryUSBSuperSpeedActive": true,
            "ConnectionActive": true,
            "PlugOrientation": 0,
            "TransportsSupported": ["CC", "USB2", "USB3", "CIO", "DisplayPort"],
        ]
    }

    func testParseHPMExtractsPortAndFlags() {
        let port = USBRegistryParser.parseHPM(hpmNode())
        XCTAssertEqual(port?.portNumber, 1)
        XCTAssertEqual(port?.name, "Port-USB-C@1")
        XCTAssertEqual(port?.hasEMarker, true)
        XCTAssertEqual(port?.isOptical, false)
        XCTAssertEqual(port?.superSpeedActive, true)
        XCTAssertEqual(port?.connectionActive, true)
        XCTAssertEqual(port?.transports, ["CC", "USB2", "USB3", "CIO", "DisplayPort"])
    }

    func testParseHPMReturnsNilWithoutPortNumber() {
        XCTAssertNil(USBRegistryParser.parseHPM(["Description": "not-a-port"]))
    }

    func testParsePowerSourcesGroupsByPortAndTakesMaxWatts() {
        let nodes: [[String: Any]] = [
            [
                "ParentBuiltInPortNumber": 3,
                "PowerSourceOptions": [
                    ["Max Current (mA)": 3000, "Max Power (mW)": 15000, "Voltage (mV)": 5000],
                    ["Max Current (mA)": 5000, "Max Power (mW)": 100000, "Voltage (mV)": 20000],
                ],
            ],
            [
                "ParentBuiltInPortNumber": 3,
                "PowerSourceOptions": [
                    ["Max Current (mA)": 500, "Max Power (mW)": 2500, "Voltage (mV)": 5000],
                ],
            ],
        ]
        let byPort = USBRegistryParser.parsePowerSources(nodes)
        XCTAssertEqual(byPort[3]?.maxPowerWatts, 100)          // 100000 mW → 100 W
        XCTAssertEqual(byPort[3]?.profiles.count, 3)           // merged across both nodes
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter USBRegistryParserTests`
Expected: FAIL — `USBRegistryParser` not defined.

- [ ] **Step 3: Write the parser**

Create `Sources/USBKit/USBRegistryParser.swift`:

```swift
import Foundation

/// Parsed `AppleHPMInterface` port node.
public struct HPMPort: Sendable {
    public let portNumber: Int
    public let name: String
    public let transports: [String]
    public let hasEMarker: Bool
    public let isOptical: Bool
    public let superSpeedActive: Bool
    public let connectionActive: Bool
    public let plugOrientation: Int
}

/// Parsed PD power capability for one port.
public struct PortPower: Sendable {
    public let portNumber: Int
    public let maxPowerWatts: Int?
    public let profiles: [PowerProfile]
}

/// Parses raw IORegistry dictionaries into capability pieces. Pure — no IOKit here.
public enum USBRegistryParser {
    public static func parseHPM(_ node: [String: Any]) -> HPMPort? {
        let name = (node["Description"] as? String) ?? (node["PortDescription"] as? String) ?? ""
        guard let portNumber = portNumber(fromDescription: name) else { return nil }

        return HPMPort(
            portNumber: portNumber,
            name: name,
            transports: (node["TransportsSupported"] as? [String]) ?? [],
            hasEMarker: boolValue(node["ActiveCable"]),
            isOptical: boolValue(node["OpticalCable"]),
            superSpeedActive: boolValue(node["IOAccessoryUSBSuperSpeedActive"]),
            connectionActive: boolValue(node["ConnectionActive"]),
            plugOrientation: intValue(node["PlugOrientation"]) ?? 0
        )
    }

    public static func parsePowerSources(_ nodes: [[String: Any]]) -> [Int: PortPower] {
        var profilesByPort: [Int: [PowerProfile]] = [:]
        var maxMilliwattsByPort: [Int: Int] = [:]

        for node in nodes {
            guard let port = intValue(node["ParentBuiltInPortNumber"]),
                  let options = node["PowerSourceOptions"] as? [[String: Any]] else { continue }

            for option in options {
                let mv = intValue(option["Voltage (mV)"]) ?? 0
                let ma = intValue(option["Max Current (mA)"]) ?? 0
                if mv > 0 || ma > 0 {
                    profilesByPort[port, default: []].append(
                        PowerProfile(voltageMillivolts: mv, currentMilliamps: ma))
                }
                if let mw = intValue(option["Max Power (mW)"]) {
                    maxMilliwattsByPort[port] = max(maxMilliwattsByPort[port] ?? 0, mw)
                }
            }
        }

        var result: [Int: PortPower] = [:]
        for port in Set(profilesByPort.keys).union(maxMilliwattsByPort.keys) {
            let watts = maxMilliwattsByPort[port].map { $0 / 1000 }
            result[port] = PortPower(portNumber: port,
                                     maxPowerWatts: watts,
                                     profiles: profilesByPort[port] ?? [])
        }
        return result
    }

    // MARK: - Helpers

    /// Extracts N from a "Port-USB-C@N" style description.
    static func portNumber(fromDescription description: String) -> Int? {
        guard let atIndex = description.lastIndex(of: "@") else { return nil }
        let suffix = description[description.index(after: atIndex)...]
        let digits = suffix.prefix { $0.isNumber }
        return Int(digits)
    }

    /// Registry booleans arrive as CFBoolean → `Bool` or `NSNumber`; normalize both.
    static func boolValue(_ any: Any?) -> Bool {
        if let b = any as? Bool { return b }
        if let n = any as? NSNumber { return n.boolValue }
        return false
    }

    static func intValue(_ any: Any?) -> Int? {
        if let i = any as? Int { return i }
        if let n = any as? NSNumber { return n.intValue }
        return nil
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --filter USBRegistryParserTests`
Expected: PASS (3 tests).

- [ ] **Step 5: Commit**

```bash
git add Sources/USBKit/USBRegistryParser.swift Tests/USBKitTests/USBRegistryParserTests.swift
git commit -m "feat(usbkit): parse HPM + power-source registry nodes"
```

---

### Task 4: system_profiler topology (protocol + real impl + JSON parsing)

Adds device identity and Thunderbolt link speed from `system_profiler -json`. Real impl spawns the tool; JSON parsing is tested against committed fixtures.

**Files:**
- Create: `Sources/USBKit/SystemProfiler.swift`
- Test: `Tests/USBKitTests/SystemProfilerTests.swift`
- Fixtures (already committed): `Tests/USBKitTests/Fixtures/thunderbolt.json`, `Tests/USBKitTests/Fixtures/usb.json`

**Interfaces:**
- Produces:
  - `protocol SystemProfiling: Sendable { func json(dataType: String) -> Data? }`
  - `struct SystemProfilerRunner: SystemProfiling` — real impl running `/usr/sbin/system_profiler -json <dataType>`.
  - `enum ThunderboltTopologyParser { static func speedByReceptacle(_ data: Data) -> [Int: String] }` — receptacle id → `current_speed_key` (e.g. `"Up to 120 Gb/s"`).

Note (from `thunderbolt.json` fixture): top-level key `SPThunderboltDataType` is an array of bus dicts; each has one or more `receptacle_<n>_tag` dicts containing `current_speed_key` and `receptacle_id_key` (a stringified port/receptacle number). Receptacle id maps to the physical port.

- [ ] **Step 1: Write the failing test**

Create `Tests/USBKitTests/SystemProfilerTests.swift`:

```swift
import XCTest
@testable import USBKit

final class SystemProfilerTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "json"))
        return try Data(contentsOf: url)
    }

    func testParsesThunderboltReceptacleSpeeds() throws {
        let speeds = ThunderboltTopologyParser.speedByReceptacle(try fixture("thunderbolt"))
        // Fixture has receptacles 1, 2, 3 all at "Up to 120 Gb/s".
        XCTAssertEqual(speeds[1], "Up to 120 Gb/s")
        XCTAssertEqual(speeds[3], "Up to 120 Gb/s")
    }

    func testMalformedDataYieldsEmpty() {
        XCTAssertTrue(ThunderboltTopologyParser.speedByReceptacle(Data("nonsense".utf8)).isEmpty)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter SystemProfilerTests`
Expected: FAIL — `ThunderboltTopologyParser` / `SystemProfiling` not defined.

- [ ] **Step 3: Write the profiler + parser**

Create `Sources/USBKit/SystemProfiler.swift`:

```swift
import Foundation

/// Abstraction over `system_profiler` so the scanner can be tested with fixtures.
public protocol SystemProfiling: Sendable {
    /// Raw `-json` output for a data type (e.g. "SPThunderboltDataType"), or nil on failure.
    func json(dataType: String) -> Data?
}

/// Real implementation: runs `/usr/sbin/system_profiler -json <dataType>`.
public struct SystemProfilerRunner: SystemProfiling {
    public init() {}

    public func json(dataType: String) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["-json", dataType]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return process.terminationStatus == 0 ? data : nil
        } catch {
            return nil
        }
    }
}

/// Parses `SPThunderboltDataType` JSON into receptacle-id → link-speed string.
public enum ThunderboltTopologyParser {
    public static func speedByReceptacle(_ data: Data) -> [Int: String] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let buses = root["SPThunderboltDataType"] as? [[String: Any]] else { return [:] }

        var result: [Int: String] = [:]
        for bus in buses {
            for (key, value) in bus where key.hasPrefix("receptacle_") && key.hasSuffix("_tag") {
                guard let tag = value as? [String: Any],
                      let idString = tag["receptacle_id_key"] as? String,
                      let id = Int(idString),
                      let speed = tag["current_speed_key"] as? String else { continue }
                result[id] = speed
            }
        }
        return result
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --filter SystemProfilerTests`
Expected: PASS (2 tests).

- [ ] **Step 5: Commit**

```bash
git add Sources/USBKit/SystemProfiler.swift Tests/USBKitTests/SystemProfilerTests.swift
git commit -m "feat(usbkit): system_profiler runner + Thunderbolt topology parser"
```

---

### Task 5: IORegistryReader + USBConnectionScanner (correlation & DataSpeed)

Ties it together: the real IOKit reader plus the scanner that correlates HPM + power + topology into `[USBPortStatus]`, deriving `DataSpeed` by the spec's rules. Correlation logic is fully tested with stubs.

**Files:**
- Create: `Sources/USBKit/IORegistryReader.swift`
- Create: `Sources/USBKit/USBConnectionScanner.swift`
- Test: `Tests/USBKitTests/USBConnectionScannerTests.swift`

**Interfaces:**
- Consumes: `HPMPort`, `PortPower`, `USBRegistryParser` (Task 3); `SystemProfiling`, `ThunderboltTopologyParser` (Task 4); models (Task 1).
- Produces:
  - `protocol IORegistryReading: Sendable { func nodes(matching className: String) -> [[String: Any]] }`
  - `struct IORegistryReader: IORegistryReading` (real IOKit impl).
  - `struct USBConnectionScanner: Sendable { init(reader: IORegistryReading = IORegistryReader(), profiler: SystemProfiling = SystemProfilerRunner()); func scan() -> [USBPortStatus] }`

**DataSpeed derivation (implemented in the scanner):**
1. `CIO` in transports → `.thunderbolt120` if the port's topology speed contains "120", else `.thunderbolt40`.
2. else `USB3` in transports **and** `superSpeedActive` → `.usb10Gbps` if topology speed contains "10", else `.usb5Gbps`.
3. else only `USB2` present → `.usb2`.
4. else → `.unknown`.
Only ports whose HPM `connectionActive` is true get a non-nil `cable`; disconnected ports report `cable: nil`.

- [ ] **Step 1: Write the failing test**

Create `Tests/USBKitTests/USBConnectionScannerTests.swift`:

```swift
import XCTest
@testable import USBKit

private struct StubReader: IORegistryReading {
    let hpm: [[String: Any]]
    let power: [[String: Any]]
    func nodes(matching className: String) -> [[String: Any]] {
        if className.contains("HPM") { return hpm }
        if className.contains("PowerSource") { return power }
        return []
    }
}

private struct StubProfiler: SystemProfiling {
    let thunderbolt: Data?
    func json(dataType: String) -> Data? {
        dataType == "SPThunderboltDataType" ? thunderbolt : nil
    }
}

final class USBConnectionScannerTests: XCTestCase {
    private func hpm(port: Int, transports: [String], connected: Bool,
                     superSpeed: Bool = false, eMarker: Bool = true) -> [String: Any] {
        [
            "Description": "Port-USB-C@\(port)",
            "ActiveCable": eMarker,
            "OpticalCable": false,
            "IOAccessoryUSBSuperSpeedActive": superSpeed,
            "ConnectionActive": connected,
            "PlugOrientation": 0,
            "TransportsSupported": transports,
        ]
    }

    private func power(port: Int, maxMilliwatts: Int) -> [String: Any] {
        [
            "ParentBuiltInPortNumber": port,
            "PowerSourceOptions": [
                ["Max Current (mA)": 5000, "Max Power (mW)": maxMilliwatts, "Voltage (mV)": 20000],
            ],
        ]
    }

    func testThunderboltPortDerives120GbpsAndPower() {
        let tb = Data("""
        {"SPThunderboltDataType":[{"receptacle_1_tag":{"current_speed_key":"Up to 120 Gb/s","receptacle_id_key":"1"}}]}
        """.utf8)
        let scanner = USBConnectionScanner(
            reader: StubReader(hpm: [hpm(port: 1, transports: ["CC", "USB2", "USB3", "CIO"], connected: true)],
                               power: [power(port: 1, maxMilliwatts: 100000)]),
            profiler: StubProfiler(thunderbolt: tb))

        let ports = scanner.scan()
        let port = try! XCTUnwrap(ports.first { $0.portNumber == 1 })
        XCTAssertEqual(port.cable?.dataSpeed, .thunderbolt120)
        XCTAssertEqual(port.cable?.supportsThunderbolt, true)
        XCTAssertEqual(port.cable?.maxPowerWatts, 100)
    }

    func testUSB3SuperSpeedDefaultsTo5Gbps() {
        let scanner = USBConnectionScanner(
            reader: StubReader(hpm: [hpm(port: 2, transports: ["CC", "USB2", "USB3"], connected: true, superSpeed: true)],
                               power: [power(port: 2, maxMilliwatts: 15000)]),
            profiler: StubProfiler(thunderbolt: nil))
        let port = try! XCTUnwrap(scanner.scan().first { $0.portNumber == 2 })
        XCTAssertEqual(port.cable?.dataSpeed, .usb5Gbps)
    }

    func testDisconnectedPortHasNoCable() {
        let scanner = USBConnectionScanner(
            reader: StubReader(hpm: [hpm(port: 3, transports: ["CC", "USB2", "USB3", "CIO", "DisplayPort"], connected: false)],
                               power: []),
            profiler: StubProfiler(thunderbolt: nil))
        let port = try! XCTUnwrap(scanner.scan().first { $0.portNumber == 3 })
        XCTAssertNil(port.cable)
        XCTAssertFalse(port.connectionActive)
    }

    func testUSB2OnlyCableIsUSB2() {
        let scanner = USBConnectionScanner(
            reader: StubReader(hpm: [hpm(port: 1, transports: ["CC", "USB2"], connected: true, eMarker: false)],
                               power: [power(port: 1, maxMilliwatts: 60000)]),
            profiler: StubProfiler(thunderbolt: nil))
        let port = try! XCTUnwrap(scanner.scan().first { $0.portNumber == 1 })
        XCTAssertEqual(port.cable?.dataSpeed, .usb2)
    }

    func testPortsAreSortedByNumber() {
        let scanner = USBConnectionScanner(
            reader: StubReader(hpm: [hpm(port: 3, transports: ["CC"], connected: false),
                                     hpm(port: 1, transports: ["CC"], connected: false)],
                               power: []),
            profiler: StubProfiler(thunderbolt: nil))
        XCTAssertEqual(scanner.scan().map(\.portNumber), [1, 3])
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter USBConnectionScannerTests`
Expected: FAIL — `IORegistryReading` / `USBConnectionScanner` not defined.

- [ ] **Step 3: Write the real IORegistry reader**

Create `Sources/USBKit/IORegistryReader.swift`:

```swift
import Foundation
import CIOKit

/// Reads matched IORegistry nodes as plain dictionaries. Injectable for tests.
public protocol IORegistryReading: Sendable {
    func nodes(matching className: String) -> [[String: Any]]
}

/// Real IOKit implementation. All reads are unprivileged.
public struct IORegistryReader: IORegistryReading {
    public init() {}

    public func nodes(matching className: String) -> [[String: Any]] {
        guard let matching = IOServiceMatching(className) else { return [] }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }

        var result: [[String: Any]] = []
        var service = IOIteratorNext(iterator)
        while service != 0 {
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = props?.takeRetainedValue() as? [String: Any] {
                result.append(dict)
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return result
    }
}
```

- [ ] **Step 4: Write the scanner**

Create `Sources/USBKit/USBConnectionScanner.swift`:

```swift
import Foundation

/// Correlates HPM ports, PD power sources, and Thunderbolt topology into
/// a per-port capability snapshot. Unprivileged.
public struct USBConnectionScanner: Sendable {
    private let reader: IORegistryReading
    private let profiler: SystemProfiling

    public init(reader: IORegistryReading = IORegistryReader(),
                profiler: SystemProfiling = SystemProfilerRunner()) {
        self.reader = reader
        self.profiler = profiler
    }

    public func scan() -> [USBPortStatus] {
        let hpmPorts = reader.nodes(matching: "AppleHPMInterface")
            .compactMap(USBRegistryParser.parseHPM)
        let powerByPort = USBRegistryParser.parsePowerSources(
            reader.nodes(matching: "IOPortFeaturePowerSource"))
        let topologySpeed = profiler.json(dataType: "SPThunderboltDataType")
            .map(ThunderboltTopologyParser.speedByReceptacle) ?? [:]

        return hpmPorts
            .map { port in
                let cable = port.connectionActive
                    ? capability(for: port,
                                 power: powerByPort[port.portNumber],
                                 topologySpeed: topologySpeed[port.portNumber])
                    : nil
                return USBPortStatus(
                    portNumber: port.portNumber,
                    name: port.name,
                    plugOrientation: port.plugOrientation,
                    connectionActive: port.connectionActive,
                    cable: cable,
                    device: nil)   // device identity is a later iteration
            }
            .sorted { $0.portNumber < $1.portNumber }
    }

    private func capability(for port: HPMPort, power: PortPower?,
                            topologySpeed: String?) -> CableCapability {
        CableCapability(
            maxPowerWatts: power?.maxPowerWatts,
            pdProfiles: power?.profiles ?? [],
            dataSpeed: dataSpeed(transports: port.transports,
                                 superSpeedActive: port.superSpeedActive,
                                 topologySpeed: topologySpeed),
            supportsThunderbolt: port.transports.contains("CIO"),
            supportsDisplayPort: port.transports.contains("DisplayPort"),
            hasEMarker: port.hasEMarker,
            isOptical: port.isOptical)
    }

    private func dataSpeed(transports: [String], superSpeedActive: Bool,
                           topologySpeed: String?) -> DataSpeed {
        if transports.contains("CIO") {
            return (topologySpeed?.contains("120") ?? false) ? .thunderbolt120 : .thunderbolt40
        }
        if transports.contains("USB3") && superSpeedActive {
            return (topologySpeed?.contains("10") ?? false) ? .usb10Gbps : .usb5Gbps
        }
        if transports.contains("USB2") { return .usb2 }
        return .unknown
    }
}
```

- [ ] **Step 5: Run test to verify it passes**

Run: `swift test --filter USBConnectionScannerTests`
Expected: PASS (5 tests).

- [ ] **Step 6: Run the whole USBKit suite**

Run: `swift test --filter USBKit`
Expected: PASS (all Task 1–5 tests).

- [ ] **Step 7: Commit**

```bash
git add Sources/USBKit/IORegistryReader.swift Sources/USBKit/USBConnectionScanner.swift Tests/USBKitTests/USBConnectionScannerTests.swift
git commit -m "feat(usbkit): IORegistry reader + connection scanner with DataSpeed derivation"
```

---

### Task 6: CLI feasibility command (verify on real hardware)

The real `IORegistryReader` / `SystemProfilerRunner` can't be unit-tested (they need this Mac's hardware). A `wattly connections` subcommand exercises them end-to-end so we confirm real ports parse before touching the UI.

**Files:**
- Modify: `Package.swift` (add `USBKit` to the `wattly` CLI target's dependencies)
- Modify: `Sources/WattlyCLI/main.swift` (register `connections` subcommand + `runConnections()`)

**Interfaces:**
- Consumes: `USBConnectionScanner`, `CapabilitySummarizer`, `USBPortStatus` (Tasks 1–5).

- [ ] **Step 1: Add USBKit to the CLI target**

In `Package.swift`, change the `wattly` executable target dependencies (line ~98) to:

```swift
            dependencies: ["WattlyKit", "USBKit"],
```

- [ ] **Step 2: Register the subcommand**

In `Sources/WattlyCLI/main.swift`, add `import USBKit` under `import WattlyKit`, and add a case to the `switch args[1]` block:

```swift
    case "connections":
        runConnections()
```

Add a line to the commands list in `printUsage()`:

```swift
    print("      connections   Show connected USB-C cables & what they can do")
```

- [ ] **Step 3: Implement the command**

Add at the end of `Sources/WattlyCLI/main.swift`:

```swift
func runConnections() {
    printSection("USB-C Connections")
    let ports = USBConnectionScanner().scan()
    if ports.isEmpty {
        print("  No USB-C ports reported (cable details unavailable on this Mac).")
        return
    }
    for port in ports {
        printSection(port.name)
        if !port.connectionActive {
            printRow("Status", "Nothing connected")
            continue
        }
        if let watts = port.cable?.maxPowerWatts {
            printRow("Max power", "\(watts) W")
        }
        if let speed = port.cable?.dataSpeed {
            printRow("Data speed", speed.displayName)
        }
        printRow("Thunderbolt", (port.cable?.supportsThunderbolt ?? false) ? "Yes" : "No")
        printRow("E-marker chip", (port.cable?.hasEMarker ?? false) ? "Yes" : "No")
        for line in CapabilitySummarizer.summarize(port.cable) {
            print("    \(line)")
        }
    }
}
```

- [ ] **Step 4: Build and run against real hardware**

Run: `swift run wattly connections`
Expected: builds cleanly; prints one section per USB-C port. With nothing plugged in, each port shows "Nothing connected". Plug in a known cable/charger and re-run to confirm the wattage, data speed, and English summary match reality.

- [ ] **Step 5: Commit**

```bash
git add Package.swift Sources/WattlyCLI/main.swift
git commit -m "feat(cli): add 'wattly connections' feasibility command"
```

---

### Task 7: AppViewModel integration

Publishes the snapshot to the UI. Scanning runs off the main actor; only the `Sendable` result crosses back. Verified by build + the CLI already proving the scanner (the `@MainActor` VM + hardware read isn't unit-tested, consistent with `reader`/`monitor`).

**Files:**
- Modify: `Sources/Wattly/AppViewModel.swift` (add published property, scanner, refresh method)
- Modify: `Sources/Wattly/WattlyApp.swift` (call refresh from the update loop)

**Interfaces:**
- Consumes: `USBConnectionScanner`, `USBPortStatus` (Tasks 1–5).
- Produces: `AppViewModel.connections: [USBPortStatus]` and `AppViewModel.refreshConnections()`.

- [ ] **Step 1: Add the published property + scanner**

In `Sources/Wattly/AppViewModel.swift`, add `import USBKit` near the top imports. Add a published property alongside the others (near line ~66):

```swift
    /// Connected USB-C ports and their cable capabilities.
    @Published var connections: [USBPortStatus] = []
```

Add a stored scanner next to the other private dependencies (near line ~244):

```swift
    private let usbScanner = USBConnectionScanner()
```

- [ ] **Step 2: Add the off-main-actor refresh**

Add to `AppViewModel` (near the other refresh methods, ~line 314):

```swift
    /// Rescan USB-C connections off the main actor; publish the Sendable snapshot.
    /// The outer `Task {}` inherits this @MainActor context, so assigning
    /// `connections` is main-actor-safe. The inner detached task captures only the
    /// Sendable `scanner` and returns a Sendable `[USBPortStatus]`, so no
    /// non-Sendable `self` crosses into the @Sendable detached closure.
    func refreshConnections() {
        let scanner = usbScanner
        Task {
            let snapshot = await Task.detached(priority: .utility) { scanner.scan() }.value
            self.connections = snapshot
        }
    }
```

- [ ] **Step 3: Drive it from the update loop (throttled)**

In `Sources/Wattly/WattlyApp.swift`, the `startUpdateLoop()` runs every second. USB scanning spawns a subprocess, so throttle it to ~every 5 s. Replace the loop body (lines ~114–119) with:

```swift
    private func startUpdateLoop() {
        updateTask = Task {
            var tick = 0
            while !Task.isCancelled {
                updateStatusItemButton()
                if tick % 5 == 0 { viewModel.refreshConnections() }
                tick += 1
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
```

- [ ] **Step 4: Build to verify it compiles**

Run: `swift build`
Expected: builds cleanly with no concurrency warnings.

- [ ] **Step 5: Commit**

```bash
git add Sources/Wattly/AppViewModel.swift Sources/Wattly/WattlyApp.swift
git commit -m "feat(app): publish USB-C connections from AppViewModel"
```

---

### Task 8: Connections tab UI

The user-facing panel: a new sidebar tab rendering one card per port. Verified by building and viewing the window.

**Files:**
- Create: `Sources/Wattly/Views/ConnectionsView.swift`
- Modify: `Sources/Wattly/Views/MainWindowView.swift` (add `.connections` case: enum, icon, group, detail switch)

**Interfaces:**
- Consumes: `AppViewModel.connections`, `USBPortStatus`, `CapabilitySummarizer` (Tasks 1–7).

- [ ] **Step 1: Register the tab in `MainWindowView`**

In `Sources/Wattly/Views/MainWindowView.swift`:

Add a case to the `SidebarItem` enum (after `.diagnostics`, line ~23):

```swift
        case connections = "Connections"
```

Add its icon in the `icon` computed property (uses an SF Symbol directly, since `icon` returns `Image` and Lucide has no cable glyph):

```swift
            case .connections: return Image(systemName: "cable.connector")
```

Add it to a sidebar group in the `group` property — put it with the `.system` diagnostics-style group:

```swift
            case .general, .diagnostics, .connections: return .system
```

Add a case to the `detail` switch (after `.diagnostics`, line ~174):

```swift
        case .connections:
            ConnectionsView(viewModel: viewModel)
```

- [ ] **Step 2: Create the view**

Create `Sources/Wattly/Views/ConnectionsView.swift`:

```swift
import SwiftUI
import USBKit

/// Lists each USB-C port and, in plain English, what the connected cable can do.
struct ConnectionsView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if viewModel.connections.isEmpty {
                    Text("Cable details aren't available on this Mac.")
                        .foregroundStyle(.secondary)
                        .padding()
                } else {
                    ForEach(viewModel.connections) { port in
                        PortCard(port: port)
                    }
                }
            }
            .padding()
        }
        .navigationTitle("Connections")
    }
}

private struct PortCard: View {
    let port: USBPortStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "cable.connector")
                    .foregroundStyle(.secondary)
                Text(port.name)
                    .font(.headline)
                Spacer()
                Text(port.connectionActive ? "Connected" : "Nothing connected")
                    .font(.caption)
                    .foregroundStyle(port.connectionActive ? .green : .secondary)
            }

            if let cable = port.cable {
                ForEach(CapabilitySummarizer.summarize(cable), id: \.self) { line in
                    Text(line)
                        .font(.callout)
                        .foregroundStyle(.primary)
                }
                HStack(spacing: 12) {
                    if let watts = cable.maxPowerWatts {
                        Label("\(watts) W", systemImage: "bolt.fill")
                    }
                    Label(cable.dataSpeed.displayName, systemImage: "speedometer")
                    if cable.hasEMarker {
                        Label("E-marked", systemImage: "checkmark.seal")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}
```

- [ ] **Step 3: Build the app**

Run: `swift build`
Expected: builds cleanly.

- [ ] **Step 4: Manual verification**

Run the app (`swift run WattlyApp`, or the project's usual run/build script), open the main window, and select the **Connections** tab. Confirm: one card per USB-C port; empty ports read "Nothing connected"; a plugged-in cable shows the English summary plus the power / speed / e-marker chips, matching what `swift run wattly connections` printed in Task 6.

- [ ] **Step 5: Commit**

```bash
git add Sources/Wattly/Views/ConnectionsView.swift Sources/Wattly/Views/MainWindowView.swift
git commit -m "feat(app): add Connections tab UI"
```

---

## Notes for the implementer

- The captured reference fixtures (`Tests/USBKitTests/Fixtures/hpm.txt`, `powersource.txt`, `thunderbolt.json`, `usb.json`) are ground truth from a real Apple Silicon Mac. If a real-hardware run in Task 6 disagrees with a parser assumption, trust the hardware and adjust the parser + its unit test together.
- **`IOServiceMatching` subclass matching:** the concrete class is `AppleHPMInterfaceType10`, but the reader matches the base `"AppleHPMInterface"`. `IOServiceMatching` matches a provider class *and its subclasses* (this is why `ioreg -c AppleHPMInterface` finds the `Type10` nodes), so the base name is correct and portable across Macs whose concrete type differs. **Verify in Task 6:** if `swift run wattly connections` reports no ports on this Mac (where we know 14 HPM nodes exist), the subclass match failed — fall back to matching the concrete `"AppleHPMInterfaceType10"` string and note it.
- `system_profiler` can take ~1 s; that's why Task 7 throttles scanning and runs it off the main actor.
- `SPUSBDataType` (`usb.json`) is captured for the later device-identity iteration; this plan leaves `USBPortStatus.device` as `nil`. Do not wire it up here (YAGNI).
