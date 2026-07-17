# USB-C Cable Capabilities — Implementation Plan (Phase 1)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax.

**Goal:** A WhatCable-style **Connections** tab: per-port plain-English headline, cable capability (speed/power/e-marker/brand), charging diagnostics, charger power levels, trust signals, and the connected USB device tree — all unprivileged.

**Architecture:** New `USBKit` target (peer to `BatteryKit`): `CIOKit → USBKit → WattlyKit → app`. Small single-responsibility units, each fixture-/inline-tested with no IOKit or subprocess. `USBConnectionScanner` correlates all sources into a Sendable `[USBPortStatus]`; `AppViewModel` publishes it; `ConnectionsView` renders it.

**Tech Stack:** Swift 6 (strict concurrency), SwiftUI, IOKit (`CIOKit`), `system_profiler -json`, XCTest.

## Global Constraints

- swift-tools-version 6.0; macOS 14+; **Apple Silicon** for cable data (degrade gracefully on Intel/older).
- **Unprivileged only** — IORegistry + `system_profiler`. No root/helper/entitlements.
- **Graceful degradation** — missing key/field ⇒ `nil`/omitted, never crash or fabricate.
- **Non-alarming trust copy** — state facts, never "fake/dangerous".
- Swift 6: snapshots `Sendable`; IOKit-handle holders value types or `@unchecked Sendable`.
- Layering: `USBKit` deps only `CIOKit`; `WattlyKit` deps `USBKit`; app & CLI `import USBKit`.
- Views reach data via `AppViewModel`; `AppViewModel` is `@MainActor` and self-constructs deps.
- Watt ceiling per USB-PD: cap voltage at 48V (50V×5A ⇒ 240W).
- Fixtures in `Tests/USBKitTests/Fixtures/` are ground truth from real hardware / the WhatCable DB — if a hardware run disagrees with a parser assumption, trust the hardware and fix parser+test together.

---

### Task 1 — DONE: USBKit target + base models (commit 19bfaa4)
### Task 2 — DONE (baseline, will extend in Task 12): CapabilitySummarizer (commit cf464f3)

> Tasks 1–2 are complete. The model in Task 1 is the *minimal* version; Task 3 extends it. Do not rewrite Task 1's file wholesale — add to it.

---

### Task 3: Extend the data model for Phase 1

Add the richer model types the expanded scope needs, alongside the existing ones.

**Files:**
- Modify: `Sources/USBKit/USBModels.swift`
- Test: `Tests/USBKitTests/USBModelsTests.swift` (extend)

**Interfaces:**
- Extends `DataSpeed` with `.usb4Gen3_40`, `.usb4Gen4_80`, `.thunderbolt120` and updates `displayName`.
- Adds `CableEMarker`, `ChargerInfo`, `Diagnostic`, `TrustSignal` (all `Sendable`); extends `CableCapability` with `eMarker: CableEMarker?`; extends `USBPortStatus` with `headline: String`, `charger: ChargerInfo?`, `deviceTree: [ConnectedDevice]`, `diagnostics: [Diagnostic]`, `trustSignals: [TrustSignal]`; extends `ConnectedDevice` with `manufacturer`, `vendorID`, `children`.

- [ ] **Step 1: Write failing tests** — append to `USBModelsTests.swift`:

```swift
func testExtendedDataSpeedDisplayNames() {
    XCTAssertEqual(DataSpeed.usb4Gen3_40.displayName, "USB4 Gen 3 (40 Gbps)")
    XCTAssertEqual(DataSpeed.usb4Gen4_80.displayName, "USB4 Gen 4 (80 Gbps)")
    XCTAssertEqual(DataSpeed.thunderbolt120.displayName, "Thunderbolt 5 (up to 120 Gbps)")
}

func testDiagnosticAndTrustSignalConstruct() {
    let d = Diagnostic(kind: .charging, severity: .good, title: "Charging well at 96W", detail: "")
    XCTAssertEqual(d.severity, .good)
    let t = TrustSignal(severity: .warning, title: "Unregistered vendor", detail: "VID 0x0138 is not in the USB-IF list.")
    XCTAssertEqual(t.severity, .warning)
}

func testConnectedDeviceTreeNests() {
    let child = ConnectedDevice(name: "USB2.0 Hub", manufacturer: nil, vendorID: nil, speed: "high_speed", children: [])
    let parent = ConnectedDevice(name: "USB2.1 Hub", manufacturer: "GenesysLogic", vendorID: 0x05E3, speed: "high_speed", children: [child])
    XCTAssertEqual(parent.children.first?.name, "USB2.0 Hub")
}
```

- [ ] **Step 2: Run to verify fail** — `swift test --filter USBModelsTests` → FAIL (new types/cases undefined).

- [ ] **Step 3: Implement** — in `Sources/USBKit/USBModels.swift`:
  1. Add the three cases to `DataSpeed` and their `displayName` strings (`"USB4 Gen 3 (40 Gbps)"`, `"USB4 Gen 4 (80 Gbps)"`, `"Thunderbolt 5 (up to 120 Gbps)"`).
  2. Add these types (full definitions):

```swift
public struct CableEMarker: Sendable {
    public let vendorID: Int
    public let productID: Int
    public let vendorName: String?      // nil ⇒ show "Unregistered"
    public let productType: String?     // e.g. "Passive Cable"
    public let rawVDO: UInt32?
    public let ratedCurrentAmps: Int?
    public let ratedMaxVolts: Int?
    public let ratedWatts: Int?
    public let isActive: Bool
    public init(vendorID: Int, productID: Int, vendorName: String?, productType: String?,
                rawVDO: UInt32?, ratedCurrentAmps: Int?, ratedMaxVolts: Int?, ratedWatts: Int?, isActive: Bool) {
        self.vendorID = vendorID; self.productID = productID; self.vendorName = vendorName
        self.productType = productType; self.rawVDO = rawVDO; self.ratedCurrentAmps = ratedCurrentAmps
        self.ratedMaxVolts = ratedMaxVolts; self.ratedWatts = ratedWatts; self.isActive = isActive
    }
}

public struct ChargerInfo: Sendable {
    public let systemReportedWatts: Int?
    public let profiles: [PowerProfile]
    public let activeProfileIndex: Int?
    public init(systemReportedWatts: Int?, profiles: [PowerProfile], activeProfileIndex: Int?) {
        self.systemReportedWatts = systemReportedWatts; self.profiles = profiles; self.activeProfileIndex = activeProfileIndex
    }
}

public struct Diagnostic: Sendable, Identifiable {
    public enum Kind: Sendable { case charging, speed, display }
    public enum Severity: Sendable { case good, info, warning }
    public let id = UUID()
    public let kind: Kind
    public let severity: Severity
    public let title: String
    public let detail: String
    public init(kind: Kind, severity: Severity, title: String, detail: String) {
        self.kind = kind; self.severity = severity; self.title = title; self.detail = detail
    }
}

public struct TrustSignal: Sendable, Identifiable {
    public enum Severity: Sendable { case info, warning }
    public let id = UUID()
    public let severity: Severity
    public let title: String
    public let detail: String
    public init(severity: Severity, title: String, detail: String) {
        self.severity = severity; self.title = title; self.detail = detail
    }
}
```
  3. Add `public let eMarker: CableEMarker?` to `CableCapability` (add to its `init` too — existing call sites in Task 2 tests pass positional args, so append the parameter with a default `eMarker: CableEMarker? = nil` to avoid breaking them).
  4. Extend `ConnectedDevice` with `manufacturer: String?`, `vendorID: Int?`, `children: [ConnectedDevice]` (update `init`; keep existing `negotiatedSpeed`→ rename to `speed` is NOT needed — add `speed` only if absent; keep the existing field names used by Task 1). To avoid churn, ADD `manufacturer`, `vendorID`, `children` with defaults and keep `name`, `vendor`, `negotiatedSpeed` as-is.
  5. Extend `USBPortStatus` with `headline: String = ""`, `charger: ChargerInfo? = nil`, `deviceTree: [ConnectedDevice] = []`, `diagnostics: [Diagnostic] = []`, `trustSignals: [TrustSignal] = []` (defaults keep Task 1 test call sites compiling).

- [ ] **Step 4: Run to verify pass** — `swift test --filter USBModelsTests` → PASS (all, including Task 1 tests unchanged).

- [ ] **Step 5: Commit**
```bash
git add Sources/USBKit/USBModels.swift Tests/USBKitTests/USBModelsTests.swift
git commit -m "feat(usbkit): extend model for cable e-marker, charger, diagnostics, trust, device tree"
```

---

### Task 4: CableVDODecoder (oracle-driven)

Decode the e-marker Cable VDO bitfield. The oracle fixture IS the spec — derive bit masks until every row passes.

**Files:**
- Create: `Sources/USBKit/CableVDODecoder.swift`
- Test: `Tests/USBKitTests/CableVDODecoderTests.swift`
- Fixture (committed): `Tests/USBKitTests/Fixtures/cable-vdo-oracle.json`

**Interfaces:**
- Produces `struct DecodedCableVDO: Sendable { let dataSpeed: DataSpeed; let currentAmps: Int; let maxVolts: Int; let watts: Int; let isActive: Bool }` and `enum CableVDODecoder { static func decode(_ vdo: UInt32) -> DecodedCableVDO }`.

**Bit layout (USB-PD Passive/Active Cable VDO) — derive to satisfy the oracle. Starting reference:**
- bits 2:0 = USB Highest Speed: 0⇒usb2, 1⇒usb5Gbps, 2⇒usb10Gbps, 3⇒usb4Gen3_40, 4⇒usb4Gen4_80.
- bits 6:5 = VBUS Current Handling: 1⇒3A, 2 (or 3)⇒5A.
- Max VBUS Voltage: derive the field (20/30/50V) that satisfies the oracle's `maxVolts` — candidate bits are around 9:8 / 4:3; **use the oracle rows to pin the exact field, do not trust these positions blindly.**
- Watts = `min(maxVolts, 48) * currentAmps`, but the oracle's `watts` is authoritative — match it (20V⇒100W@5A, 30V⇒150W@5A, 50V⇒240W@5A, 20V⇒60W@3A, 50V⇒144W@3A).
- Cable termination (passive/active): bits ~22:21; `isActive` must match the oracle `type`.

The implementer MUST iterate mask/shift constants until the test (below) passes for **all** oracle rows. If a field can't be reconciled across all rows, report DONE_WITH_CONCERNS naming the rows that don't fit.

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import USBKit

final class CableVDODecoderTests: XCTestCase {
    private struct Oracle: Decodable { let rows: [Row] }
    private struct Row: Decodable {
        let vdo: String; let speed: String; let currentAmps: Int
        let maxVolts: Int; let watts: Int; let type: String
    }
    private func speed(_ s: String) -> DataSpeed {
        switch s {
        case "usb2": return .usb2
        case "usb5Gbps": return .usb5Gbps
        case "usb10Gbps": return .usb10Gbps
        case "usb4Gen3_40": return .usb4Gen3_40
        case "usb4Gen4_80": return .usb4Gen4_80
        default: return .unknown
        }
    }
    func testDecodesEveryOracleRow() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "cable-vdo-oracle", withExtension: "json"))
        let oracle = try JSONDecoder().decode(Oracle.self, from: Data(contentsOf: url))
        XCTAssertGreaterThan(oracle.rows.count, 20)
        for row in oracle.rows {
            let raw = UInt32(row.vdo.dropFirst(2), radix: 16)!   // strip "0x"
            let d = CableVDODecoder.decode(raw)
            XCTAssertEqual(d.dataSpeed, speed(row.speed), "speed for \(row.vdo)")
            XCTAssertEqual(d.currentAmps, row.currentAmps, "current for \(row.vdo)")
            XCTAssertEqual(d.maxVolts, row.maxVolts, "volts for \(row.vdo)")
            XCTAssertEqual(d.watts, row.watts, "watts for \(row.vdo)")
            XCTAssertEqual(d.isActive, row.type == "active", "type for \(row.vdo)")
        }
    }
}
```

- [ ] **Step 2: Run to verify fail** — `swift test --filter CableVDODecoderTests` → FAIL (undefined).

- [ ] **Step 3: Implement `CableVDODecoder`** — write `decode` with named mask/shift constants; iterate against the oracle until green. Map current-field 0 to the observed 5A (per oracle rows whose current byte low bits are 0 but decode to 5A — the oracle is authoritative). Keep the function pure.

- [ ] **Step 4: Run to verify pass** — `swift test --filter CableVDODecoderTests` → PASS (all oracle rows).

- [ ] **Step 5: Commit**
```bash
git add Sources/USBKit/CableVDODecoder.swift Tests/USBKitTests/CableVDODecoderTests.swift
git commit -m "feat(usbkit): cable e-marker VDO decoder (oracle-validated)"
```

---

### Task 5: VendorDatabase (usb.ids → vendor name)

**Files:**
- Create: `Sources/USBKit/VendorDatabase.swift`
- Create: `Sources/USBKit/Resources/usb.ids` (curated subset — see Step 1)
- Modify: `Package.swift` (add `resources: [.process("Resources")]` to the `USBKit` target)
- Test: `Tests/USBKitTests/VendorDatabaseTests.swift`

**Interfaces:** `struct VendorDatabase: Sendable { init(); func name(forVID vid: Int) -> String? }` — parses `usb.ids` vendor lines (`<4-hex-tab>Name`), lazily/once.

- [ ] **Step 1: Create the bundled `usb.ids` subset.** Create `Sources/USBKit/Resources/usb.ids` in the standard USB-IF format (`vvvv<TAB>Vendor Name`, one per line, `#` comments allowed). Include at minimum the VIDs the tests and fixtures use, verbatim names:
```
# USB-IF vendor IDs (subset bundled with USBKit). Source: http://www.linux-usb.org/usb.ids
04e8	Samsung Electronics Co., Ltd
05ac	Apple, Inc.
05e3	GenesysLogic
0bda	Realtek Semiconductor Corp.
01b6	CalDigit, Inc.
2109	VIA Labs, Inc.
20c2	Sumitomo Electric
2c01	Dongguan Arin Electronics
```
> A follow-up can drop in the full `usb.ids` (~600 KB) to expand coverage; the parser is format-compatible.

- [ ] **Step 2: Write the failing test**
```swift
import XCTest
@testable import USBKit

final class VendorDatabaseTests: XCTestCase {
    func testKnownVIDsResolveToNames() {
        let db = VendorDatabase()
        XCTAssertEqual(db.name(forVID: 0x04E8), "Samsung Electronics Co., Ltd")
        XCTAssertEqual(db.name(forVID: 0x2C01), "Dongguan Arin Electronics")
    }
    func testUnknownVIDReturnsNil() {
        XCTAssertNil(VendorDatabase().name(forVID: 0xFFFF))
    }
}
```

- [ ] **Step 3: Run to verify fail** — `swift test --filter VendorDatabaseTests` → FAIL.

- [ ] **Step 4: Implement** `VendorDatabase`:
```swift
import Foundation

public struct VendorDatabase: Sendable {
    private let names: [Int: String]
    public init() {
        var map: [Int: String] = [:]
        if let url = Bundle.module.url(forResource: "usb.ids", withExtension: nil),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            for line in text.split(separator: "\n") {
                if line.hasPrefix("#") || line.hasPrefix("\t") { continue }   // skip comments + product lines
                guard let tab = line.firstIndex(of: "\t") else { continue }
                let hex = line[..<tab]
                let name = line[line.index(after: tab)...].trimmingCharacters(in: .whitespaces)
                if let vid = Int(hex, radix: 16), !name.isEmpty { map[vid] = name }
            }
        }
        names = map
    }
    public func name(forVID vid: Int) -> String? { names[vid] }
}
```

- [ ] **Step 5: Run to verify pass** — `swift test --filter VendorDatabaseTests` → PASS.

- [ ] **Step 6: Commit**
```bash
git add Package.swift Sources/USBKit/VendorDatabase.swift Sources/USBKit/Resources/usb.ids Tests/USBKitTests/VendorDatabaseTests.swift
git commit -m "feat(usbkit): bundled USB-IF vendor-ID name lookup"
```

---

### Task 6: USBIdentityParser (SOP / SOP′ nodes)

Parse the `IOPortTransportComponentCC…` identity nodes into cable & device identity, keyed by port.

**Files:** Create `Sources/USBKit/USBIdentityParser.swift`; Test `Tests/USBKitTests/USBIdentityParserTests.swift`.

**Interfaces:**
- `struct PortIdentity: Sendable { let portNumber: Int; let cableVID: Int?; let cablePID: Int?; let cableProductType: String?; let cableVDO: UInt32?; let deviceVID: Int?; let devicePID: Int? }`
- `enum USBIdentityParser { static func parse(_ nodes: [[String: Any]]) -> [Int: PortIdentity] }`

Real values (from `identity.txt`): node `Description` = `Port-USB-C@3/CC/SOP'` (cable) or `…/CC/SOP` (device); `Vendor ID`, `Product ID` ints; cable node `Metadata.VDOs` is an array whose relevant Cable VDO is decodable (use the first VDO whose value is non-zero and not the ID-header; **the oracle-format value** — the implementer picks the VDO index that matches decodable ratings, defaulting to element index 0). Port number from `@N` in `Description`.

- [ ] **Step 1: Write failing test** — build inline nodes mirroring `identity.txt`:
```swift
import XCTest
@testable import USBKit

final class USBIdentityParserTests: XCTestCase {
    private func node(desc: String, vid: Int, pid: Int, vdos: [Any]? = nil, productType: String? = nil) -> [String: Any] {
        var meta: [String: Any] = ["Vendor ID": vid, "Product ID": pid]
        if let vdos { meta["VDOs"] = vdos }
        if let productType { meta["Product Type Description"] = productType }
        var n: [String: Any] = ["Description": desc, "Vendor ID": vid, "Product ID": pid, "Metadata": meta]
        if let productType { n["Product Type Description"] = productType }
        return n
    }
    func testGroupsCableAndDeviceByPort() {
        let nodes = [
            node(desc: "Port-USB-C@3/CC/SOP", vid: 1256, pid: 63049),
            node(desc: "Port-USB-C@3/CC/SOP'", vid: 11265, pid: 0,
                 vdos: [Data([0x18,0x00,0x2c,0x01])], productType: "Passive Cable"),
        ]
        let byPort = USBIdentityParser.parse(nodes)
        XCTAssertEqual(byPort[3]?.deviceVID, 1256)
        XCTAssertEqual(byPort[3]?.cableVID, 11265)
        XCTAssertEqual(byPort[3]?.cableProductType, "Passive Cable")
    }
}
```
> Note: registry VDOs arrive as `Data` (little-endian 4 bytes) or `NSNumber`; the parser must accept both and produce a `UInt32`. The test uses `Data`; add an assertion on `cableVDO` once the byte order is confirmed against `identity.txt` during implementation.

- [ ] **Step 2: Run to verify fail** — `swift test --filter USBIdentityParserTests` → FAIL.

- [ ] **Step 3: Implement** `USBIdentityParser`. Distinguish device vs cable by whether `Description` ends with `SOP'` (cable/SOP-prime) vs `SOP` (device). Reuse `USBRegistryParser.portNumber(fromDescription:)` (Task 7) — if Task 7 isn't done yet, inline the same `@N` parse and refactor later. Decode a `Data` VDO as little-endian `UInt32`.

- [ ] **Step 4: Run to verify pass** — `swift test --filter USBIdentityParserTests` → PASS.

- [ ] **Step 5: Commit**
```bash
git add Sources/USBKit/USBIdentityParser.swift Tests/USBKitTests/USBIdentityParserTests.swift
git commit -m "feat(usbkit): parse SOP/SOP' cable & device identity nodes"
```

---

### Task 7: USBRegistryParser (HPM + PowerSource)

Same as the original Task 3 in the pre-expansion plan — HPM ports + PD profiles.

**Files:** Create `Sources/USBKit/USBRegistryParser.swift`; Test `Tests/USBKitTests/USBRegistryParserTests.swift`.

**Interfaces:**
- `struct HPMPort: Sendable { portNumber, name, transports:[String], hasEMarker, isOptical, superSpeedActive, connectionActive, plugOrientation }`
- `struct PortPower: Sendable { portNumber, maxPowerWatts:Int?, profiles:[PowerProfile] }`
- `enum USBRegistryParser { static func parseHPM(_:) -> HPMPort?; static func parsePowerSources(_:) -> [Int: PortPower]; static func portNumber(fromDescription:) -> Int?; static func boolValue(_:) -> Bool; static func intValue(_:) -> Int? }`

Implement exactly as the original plan's Task 3 (HPM keys: `Description`/`PortDescription`, `TransportsSupported`, `ActiveCable`, `OpticalCable`, `IOAccessoryUSBSuperSpeedActive`, `ConnectionActive`, `PlugOrientation`; PowerSource: `ParentBuiltInPortNumber`, `PowerSourceOptions` with `Voltage (mV)`/`Max Current (mA)`/`Max Power (mW)`; group profiles + max-watts by port; booleans arrive as `Bool`/`NSNumber`).

- [ ] **Step 1: Write failing tests** (parse HPM node → port#/flags/transports; parse power sources → grouped profiles + max watts). Use the inline-dict tests from the original plan verbatim.
- [ ] **Step 2: Run fail** — `swift test --filter USBRegistryParserTests`.
- [ ] **Step 3: Implement** per the interfaces above.
- [ ] **Step 4: Run pass**.
- [ ] **Step 5: Commit** `feat(usbkit): parse HPM + power-source registry nodes`.

---

### Task 8: USBDeviceTreeParser + ThunderboltTopologyParser

`SPUSBDataType` nested tree + `SPThunderboltDataType` link speeds.

**Files:** Create `Sources/USBKit/SystemProfiler.swift` (protocol + runner + both parsers); Test `Tests/USBKitTests/SystemProfilerTests.swift`; Fixtures `thunderbolt.json`, `usb.json` (committed).

**Interfaces:**
- `protocol SystemProfiling: Sendable { func json(dataType: String) -> Data? }` + `struct SystemProfilerRunner: SystemProfiling` (runs `/usr/sbin/system_profiler -json <type>`).
- `enum ThunderboltTopologyParser { static func speedByReceptacle(_ data: Data) -> [Int: String] }` (as original plan Task 4).
- `enum USBDeviceTreeParser { static func devices(_ data: Data) -> [ConnectedDevice] }` — walk `SPUSBDataType`, each item → `ConnectedDevice(name: _name, manufacturer: manufacturer, vendorID: parse(vendor_id), speed: speed/device_speed, children: recurse(_items))`.

- [ ] **Step 1: Write failing tests**
```swift
func testThunderboltReceptacleSpeeds() throws {
    let speeds = ThunderboltTopologyParser.speedByReceptacle(try fixture("thunderbolt"))
    XCTAssertEqual(speeds[1], "Up to 120 Gb/s")
}
func testUSBDeviceTreeNestsHubsAndLAN() throws {
    let devices = USBDeviceTreeParser.devices(try fixture("usb"))
    let hub = devices.flatMap { [$0] + $0.children }.first { $0.name.contains("USB3.2 Hub") }
    XCTAssertNotNil(hub)
    XCTAssertEqual(hub?.manufacturer, "GenesysLogic")
    XCTAssertTrue(hub!.children.contains { $0.name.contains("LAN") })
}
func testMalformedYieldsEmpty() {
    XCTAssertTrue(ThunderboltTopologyParser.speedByReceptacle(Data("x".utf8)).isEmpty)
    XCTAssertTrue(USBDeviceTreeParser.devices(Data("x".utf8)).isEmpty)
}
```
(with a `fixture(_:)` helper loading `Bundle.module.url(forResource:withExtension:"json")`.)

- [ ] **Step 2: Run fail**. **Step 3: Implement** (JSONSerialization; recurse `_items`; `vendor_id` like `"apple_vendor_id"` or `"0x05e3"` → parse trailing hex if present else nil). **Step 4: Run pass**.
- [ ] **Step 5: Commit** `feat(usbkit): system_profiler device tree + Thunderbolt topology parsers`.

---

### Task 9: TrustSignalEngine

**Files:** Create `Sources/USBKit/TrustSignalEngine.swift`; Test `Tests/USBKitTests/TrustSignalEngineTests.swift`.

**Interfaces:** `enum TrustSignalEngine { static func signals(for eMarker: CableEMarker?) -> [TrustSignal] }`.

Rules (non-alarming): e-marker present but `vendorName == nil` (unregistered VID) → info "Vendor not in the USB-IF list"; `vendorID == 0 && productID == 0` → warning "Blank e-marker identity"; `ratedWatts` present but `> 240` or `ratedMaxVolts > 50` → warning "Power rating outside USB-PD range". No e-marker → `[]` (basic cable is normal, not flagged).

- [ ] **Step 1: Failing tests** — one per rule + the empty case (assert exact `title`/`severity`).
- [ ] **Step 2: fail** → **Step 3: implement** → **Step 4: pass**.
- [ ] **Step 5: Commit** `feat(usbkit): cable trust-signal engine`.

---

### Task 10: ChargingDiagnostics + HeadlineGenerator

**Files:** Create `Sources/USBKit/ChargingDiagnostics.swift`, `Sources/USBKit/HeadlineGenerator.swift`; Tests `Tests/USBKitTests/ChargingDiagnosticsTests.swift`, `Tests/USBKitTests/HeadlineGeneratorTests.swift`.

**Interfaces:**
- `enum ChargingDiagnostics { static func diagnostics(cableWatts: Int?, chargerMaxWatts: Int?, drawWatts: Int?, batteryFull: Bool) -> [Diagnostic] }`
- `enum HeadlineGenerator { static func headline(connectionActive: Bool, cable: CableCapability?, chargerMaxWatts: Int?, hasDisplay: Bool, hasThunderbolt: Bool, hasDevice: Bool) -> String }`

Logic per spec's "Charging diagnostics" and "Headline taxonomy" sections. Exact strings, e.g.:
- batteryFull → `Diagnostic(.charging,.info,"Battery full, not charging",…)`
- cableWatts < chargerMax and draw≈cableWatts → `.warning,"Cable is limiting charging speed"`
- draw≈chargerMax → `.good,"Charging well at \(draw)W"`
- else → `.info,"Charging at \(draw)W (charger can do up to \(max)W)"`
- Headline: `!connectionActive`→"Nothing connected"; thunderbolt→"Thunderbolt / USB4"; display→"USB-C with video"; charger present→"Charging · \(max)W charger"; slow/charge-only cable→"Slow USB device or charge-only cable"; else "USB device".

- [ ] **Step 1: Failing tests** — a case per branch with exact expected strings.
- [ ] **Step 2: fail** → **Step 3: implement** → **Step 4: pass**.
- [ ] **Step 5: Commit** `feat(usbkit): charging diagnostics + headline generator`.

---

### Task 11: IORegistryReader + USBConnectionScanner (correlation)

Real IOKit reader + the scanner that fuses everything into `[USBPortStatus]`.

**Files:** Create `Sources/USBKit/IORegistryReader.swift`, `Sources/USBKit/USBConnectionScanner.swift`; Test `Tests/USBKitTests/USBConnectionScannerTests.swift`.

**Interfaces:**
- `protocol IORegistryReading: Sendable { func nodes(matching className: String) -> [[String: Any]] }` + `struct IORegistryReader: IORegistryReading` (IOKit: `IOServiceMatching`→`IOServiceGetMatchingServices`→iterate→`IORegistryEntryCreateCFProperties`, as in the original plan; matches base class incl. subclasses).
- `struct USBConnectionScanner: Sendable { init(reader: IORegistryReading = IORegistryReader(), profiler: SystemProfiling = SystemProfilerRunner(), vendors: VendorDatabase = VendorDatabase(), adapterWatts: Int? = nil); func scan() -> [USBPortStatus] }`

Scan pipeline per port:
1. HPM ports (`USBRegistryParser.parseHPM` over `nodes("AppleHPMInterface")`).
2. `powerByPort = parsePowerSources(nodes("IOPortFeaturePowerSource"))`.
3. `identityByPort = USBIdentityParser.parse(nodes("IOPortTransportComponentCC"))`.
4. topology speeds (`SPThunderboltDataType`); device tree (`SPUSBDataType`) — device tree isn't per-port-correlated in Phase 1, attach the whole tree to each connected port's `deviceTree` OR to the first connected port; **attach to every connected port** for simplicity (documented limitation).
5. For each connected HPM port build `CableEMarker` (identity VID/PID + `VendorDatabase.name` + `CableVDODecoder.decode(cableVDO)` ratings), `CableCapability` (DataSpeed via the original rules, overridden by the decoded VDO speed when present), `ChargerInfo` (profiles + `systemReportedWatts` from adapterWatts + `activeProfileIndex` = highest profile ≤ drawn, best-effort nil), `TrustSignalEngine.signals`, `ChargingDiagnostics.diagnostics`, `HeadlineGenerator.headline`.
6. Sort by portNumber.

- [ ] **Step 1: Failing tests** — stub reader (returns HPM/PowerSource/identity dicts by className) + stub profiler; assert a fully-populated `USBPortStatus`: thunderbolt cable → dataSpeed, eMarker vendorName resolved via VendorDatabase, headline, a charging diagnostic, and a trust signal; a disconnected port → `cable == nil`, headline "Nothing connected"; ports sorted.
- [ ] **Step 2: Run fail** → **Step 3: implement reader** → **Step 4: implement scanner** → **Step 5: Run pass** → **Step 6: run full `swift test --filter USBKit`**.
- [ ] **Step 7: Commit** `feat(usbkit): IORegistry reader + connection scanner correlation`.

---

### Task 12: Extend CapabilitySummarizer for the rich card

Rework the baseline summarizer (Task 2) into the detail lines the card shows, and add the two missing edge-case tests the Task 2 review flagged.

**Files:** Modify `Sources/USBKit/CapabilitySummarizer.swift`; Test `Tests/USBKitTests/CapabilitySummarizerTests.swift`.

- Add manufacturer line when `cable.eMarker?.vendorName` present ("Made by …"); add "Cable rated for {A} A at up to {V} V (~{W} W)" when e-marker ratings present; keep existing speed/power/e-marker lines.
- Remove the unused `import Foundation` (Task 2 minor).
- Add tests for: `maxPowerWatts: nil` (data-only line) and `isOptical: true` (optical feature line), plus a manufacturer-line case.

- [ ] **Step 1: Failing tests** (new cases). **Step 2: fail** → **Step 3: implement** → **Step 4: pass**.
- [ ] **Step 5: Commit** `feat(usbkit): extend capability summarizer (ratings, manufacturer, edge cases)`.

---

### Task 13: CLI feasibility command (`wattly connections`)

Exercise the real readers on hardware.

**Files:** Modify `Package.swift` (`wattly` target dep `+ "USBKit"`); Modify `Sources/WattlyCLI/main.swift`.

- Add `import USBKit`; `case "connections": runConnections()`; usage line.
- `runConnections()` prints, per port: headline, cable speed/power/e-marker/vendor, charger levels, diagnostics, and the device tree (indented). If `scan()` empty → "Cable details unavailable on this Mac."

- [ ] **Step 1: Implement** the command (no unit test — this is the hardware harness). **Step 2: Build+run** `swift run wattly connections`; verify against reality (plug a known cable/charger; compare wattage, speed, vendor, diagnostics). If a parser is wrong, fix it + its unit test (loop back to the relevant task).
- [ ] **Step 3: Commit** `feat(cli): 'wattly connections' feasibility command`.

---

### Task 14: AppViewModel integration

**Files:** Modify `Sources/Wattly/AppViewModel.swift`, `Sources/Wattly/WattlyApp.swift`.

- `import USBKit`; `@Published var connections: [USBPortStatus] = []`; `private let usbScanner = USBConnectionScanner()` — but the scanner needs `adapterWatts`; construct it per-scan with current `batteryStatus?.adapterWatts`.
- `func refreshConnections()`:
```swift
func refreshConnections() {
    let watts = batteryStatus?.adapterWatts.map { Int($0.rounded()) }
    Task {
        let snapshot = await Task.detached(priority: .utility) {
            USBConnectionScanner(adapterWatts: watts).scan()
        }.value
        self.connections = snapshot
    }
}
```
- In `WattlyApp.startUpdateLoop()`, call `viewModel.refreshConnections()` every ~5th tick (throttle), as in the original plan.

- [ ] **Step 1: Implement**. **Step 2: `swift build`** clean (no concurrency warnings). **Step 3: Commit** `feat(app): publish USB-C connections from AppViewModel`.

---

### Task 15: Connections tab UI

**Files:** Create `Sources/Wattly/Views/ConnectionsView.swift`; Modify `Sources/Wattly/Views/MainWindowView.swift`.

- Register `.connections` in `SidebarItem` (icon `Image(systemName: "cable.connector")`, `.system` group, detail `ConnectionsView(viewModel:)`).
- `ConnectionsView`: `ScrollView` of `PortCard`s; empty snapshot → "Cable details aren't available on this Mac."; a `@AppStorage("usbShowTechnicalDetails")` toggle at top.
- `PortCard` renders: headline (bold) + status; `Diagnostic` rows (colour by severity, SF Symbols); orange trust banner when a `.warning` trust signal exists; cable detail lines (`CapabilitySummarizer.summarize`); charger power levels (each `PowerProfile`, active highlighted); recursive device-tree list; and, when the toggle is on, a technical section (VID/PID hex, raw VDO hex, transports).

- [ ] **Step 1: Implement** the view + registration. **Step 2: `swift build`** clean. **Step 3: Manual** — run app, open Connections tab, compare to `wattly connections` output; verify empty/technical-toggle/diagnostic rendering. **Step 4: Commit** `feat(app): Connections tab UI`.

---

### Task 16: Onboarding — menu-bar vs Dock choice

**Files:** Modify `Sources/Wattly/Views/SetupWizardView.swift` (+ `AppViewModel` storage if needed).

- Add a step (or augment the welcome step) offering "Menu bar (recommended)" vs "Dock app", backed by an existing/new `@AppStorage` that toggles `NSApp.setActivationPolicy(.accessory/.regular)`. Reuse the wizard's existing step chrome — do not build a parallel flow.

- [ ] **Step 1: Implement**. **Step 2: `swift build`** clean. **Step 3: Manual** — first-run wizard shows the choice; switching updates Dock/menu-bar presence. **Step 4: Commit** `feat(app): onboarding menu-bar vs dock choice`.

---

## Self-review notes
- Spec coverage: headline (T10/T15), VDO decode (T4), vendor identity+name (T5/T6), trust signals (T9), charging diagnostics (T10), charger levels (T7/T15), device tree (T8/T15), technical toggle (T15), onboarding (T16), graceful degradation (parsers + T15 empty state). All mapped.
- Types are consistent across tasks (`CableEMarker`, `ChargerInfo`, `Diagnostic`, `TrustSignal`, `PortIdentity`, `HPMPort`, `PortPower`, `DecodedCableVDO`).
- The VDO bit layout is intentionally not hard-coded in prose — the oracle fixture is the executable spec; the implementer iterates to green (Task 4).
- Device-tree→port correlation is a documented Phase-1 simplification (attach whole tree to each connected port); precise per-port USB correlation is deferred.
