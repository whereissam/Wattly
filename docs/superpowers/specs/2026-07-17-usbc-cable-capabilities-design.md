# USB-C Cable Capabilities — Design

**Date:** 2026-07-17
**Status:** Approved for planning
**Inspiration:** [whatcable](https://github.com/darrylmorley/whatcable) — a macOS menu bar app that tells you, in plain English, what each USB-C cable plugged into your Mac can actually do.

## Goal

Add a **Connections** tab to Wattly that, for each physical USB-C port, describes in
plain English what the connected cable and device can do: charging power, data speed,
Thunderbolt/USB4 support, video output, and whether the cable has an identification
(e-marker) chip. This answers the everyday question *"is this the good cable or the
charge-only one?"* without the user reading spec sheets.

**Scope:** a focused capability panel. **Explicitly out of scope** (YAGNI): a bundled
brand/model cable-identity database, SQLite vendor-ID matching, and a full Thunderbolt
topology tree. Those belong to a possible later iteration, not this one.

**Deferred to a future iteration:** connected-device identity (the `ConnectedDevice`
type below). `SPUSBDataType` gives no clean physical-port number, so correlating a USB
device back to the port it's plugged into is unreliable. The `ConnectedDevice` type is
still defined so it can be populated later without a model change, but in this iteration
`USBPortStatus.device` is always `nil` and the UI shows cable capability only (plus a
"Connected / Nothing connected" status). The `SPUSBDataType` fixture is captured for
that future work.

## Non-negotiable constraints

- **Unprivileged only.** All reads go through the IORegistry and `system_profiler`.
  No root, no privileged helper, no new entitlements. This matches Wattly's existing
  pattern (`PowerTelemetry` reads are all unprivileged).
- **Graceful degradation.** The private IORegistry keys are present and stable on
  recent macOS / Apple Silicon, but any absent key degrades to "unknown" in the UI
  rather than crashing or guessing.

## Data sources (verified on this machine, Apple Silicon)

Hybrid — two sources, correlated by built-in USB-C port number:

1. **IORegistry — `AppleHPMInterfaceType10`** (one node per USB-C port). Keys used:
   - `PortTypeDescription` → "USB-C"
   - `ActiveCable` (Yes/No) → cable has an **e-marker** chip
   - `OpticalCable` (Yes/No) → optical cable
   - `IOAccessoryUSBSuperSpeedActive` (Yes/No) → SuperSpeed link active
   - `TransportsSupported` (array) → contains `CC`, `USB2`, `USB3`, `CIO`
     (= Thunderbolt/USB4), `DisplayPort`
   - `ConnectionActive` (Yes/No) → something is plugged in
   - `PlugOrientation` (int)
   - Port number parsed from `Description` / `PortDescription` (e.g. `Port-USB-C@1`).

2. **IORegistry — `IOPortFeaturePowerSource`** (PD profiles). Keys used:
   - `ParentBuiltInPortNumber` → correlation key to the HPM node
   - `PowerSourceName` (e.g. "Brick ID", "TypeC")
   - `PowerSourceOptions` (array of dicts): `Max Current (mA)`, `Max Power (mW)`,
     `Voltage (mV)`, `Class`. Max wattage = max `Max Power (mW)` across options.

3. **`system_profiler -json SPThunderboltDataType` / `SPUSBDataType`** — connected
   device names, vendor, and negotiated link speed / topology. Parsed from `-json`
   output (not the human-readable form).

Real fixtures for all four were captured from this machine and will be committed under
`Tests/USBKitTests/Fixtures/` so the parser is tested against ground truth.

## Architecture & layering

New Swift Package target **`USBKit`**, a peer to `BatteryKit`:

```
CIOKit → USBKit → WattlyKit → (Wattly app)
```

`USBKit` has no dependency on `BatteryKit`. Three units, each with one responsibility:

### `IORegistryReader` (protocol + real impl)
Walks the IOService plane for a given class name and returns each matched node as a
plain `[String: Any]` dictionary (recursively including relevant child transport nodes).
Defined as a protocol so tests inject fixture dictionaries and never touch IOKit.

- **What it does:** class name → `[[String: Any]]`.
- **How you use it:** `reader.nodes(matching: "AppleHPMInterface")`.
- **Depends on:** `CIOKit` (real impl only).

### `USBConnectionScanner`
Correlates HPM nodes with power-source nodes by built-in port number, merges
`system_profiler` topology, and returns the snapshot. `Sendable` output.

- **What it does:** `scan() -> [USBPortStatus]`.
- **How you use it:** `USBConnectionScanner(reader:profiler:).scan()`.
- **Depends on:** `IORegistryReader`, a `SystemProfiler` reader (also protocol-injected).

### `CapabilitySummarizer`
Pure functions: `CableCapability` → `[String]` plain-English lines. No I/O. Fully
deterministic, so its output strings are asserted exactly in tests.

## Data model

```swift
public struct USBPortStatus: Sendable, Identifiable {
    public let portNumber: Int
    public let name: String                 // "Port-USB-C@1"
    public let plugOrientation: Int
    public let connectionActive: Bool
    public let cable: CableCapability?       // nil when nothing plugged in
    public let device: ConnectedDevice?      // nil when cable-only / charger
}

public struct CableCapability: Sendable {
    public let maxPowerWatts: Int?           // from PowerSourceOptions max mW; nil = unknown
    public let pdProfiles: [PowerProfile]
    public let dataSpeed: DataSpeed
    public let supportsThunderbolt: Bool     // "CIO" in TransportsSupported
    public let supportsDisplayPort: Bool     // "DisplayPort" in TransportsSupported
    public let hasEMarker: Bool              // ActiveCable == Yes
    public let isOptical: Bool
}

public struct PowerProfile: Sendable {
    public let voltageMillivolts: Int
    public let currentMilliamps: Int
    public var watts: Int { voltageMillivolts * currentMilliamps / 1_000_000 }
}

public enum DataSpeed: Sendable {
    case usb2            // 480 Mbps
    case usb5Gbps        // USB 3.x Gen 1
    case usb10Gbps       // USB 3.x Gen 2
    case thunderbolt40   // TB3 / USB4 / TB4
    case thunderbolt120  // TB5
    case unknown
}
```

**`DataSpeed` derivation (explicit, to avoid ambiguity):**
1. `CIO` in `TransportsSupported` → Thunderbolt/USB4. Pick `.thunderbolt120` vs
   `.thunderbolt40` from the `system_profiler` Thunderbolt link speed for that port
   (e.g. "Up to 120 Gb/s"); default `.thunderbolt40` when the speed string is absent.
2. Else `USB3` in `TransportsSupported` **and** `IOAccessoryUSBSuperSpeedActive == Yes`
   → use the `system_profiler` USB negotiated speed to choose `.usb10Gbps` vs
   `.usb5Gbps`; default `.usb5Gbps` when unavailable.
3. Else only `USB2` → `.usb2`.
4. Else (no transports readable, no e-marker) → `.unknown`.

`TransportsSupported` reflects the **port's** capability; when a cable is present it is
the intersection the cable actually carries, so it is the correct source for what *this
cable* can do. When no cable is connected, `dataSpeed` is left `.unknown`.

```swift

public struct ConnectedDevice: Sendable {
    public let name: String
    public let vendor: String?
    public let negotiatedSpeed: String?      // from system_profiler
}
```

### Plain-English translation examples
- Full cable: *"This cable can charge at up to 100 W and move data at 10 Gbps. It
  supports Thunderbolt and video output over USB-C."*
- No e-marker: *"This cable has no identification chip, so its data speed can't be read —
  it's likely a basic charge-only cable."*
- Charge-only detected: *"Charging up to 60 W. Data is limited to USB 2.0 (480 Mbps)."*

## UI — Connections tab

- New `ConnectionsView` in `Sources/Wattly/Views/`, registered in `MainWindowView`
  alongside the existing tabs (Dashboard, Insights, Diagnostics, Power Flow, …).
- One card per USB-C port:
  - **Header:** port name + live status — *Nothing connected* / *Cable only* / device name.
  - **Body:** plain-English capability lines from `CapabilitySummarizer`.
  - **Limiting-factor note** (subtle): when the actively negotiated power/speed is below
    the cable's rating, note it (reuses adapter-wattage data Wattly already reads). Only
    shown when data is available; never speculative.
- Views reach the data through `AppViewModel`, per the existing convention (views don't
  import lower kits directly unless they reference those types).

### View model integration
- `AppViewModel` gains `@Published var connections: [USBPortStatus] = []`.
- Refreshed on the existing update loop and on wake. IOKit / `system_profiler` reads run
  **off the main actor**; only the `Sendable` snapshot is published back on the main actor.

## Error handling & edge cases

| Situation | Behavior |
|---|---|
| A registry key is missing | That field becomes `.unknown` / `nil`; UI states it plainly. |
| No `AppleHPMInterface` nodes (Intel / older macOS) | Tab shows "Cable details aren't available on this Mac" — not an empty list. |
| `system_profiler` slow or fails | Skip topology; still render PD + transport from the registry. |
| Port with nothing connected | Card shows *Nothing connected*; no fabricated capabilities. |

## Testing

`Tests/USBKitTests/`:
- **Parser tests** feed committed fixture dictionaries (captured from real `ioreg`
  output) into `USBConnectionScanner` with a stub `IORegistryReader` → assert parsed
  `CableCapability` values.
- **`system_profiler` JSON** parsed from a committed fixture `.json` → assert
  `ConnectedDevice` values.
- **Summarizer tests** assert the exact plain-English strings for each capability shape
  (full cable, no e-marker, charge-only, unknown).
- No test touches IOKit or spawns `system_profiler`.

## Build notes

- Add `USBKit` target + `USBKitTests` to `Package.swift`. Because `ConnectionsView`
  references `USBPortStatus` and friends, the `Wattly` app target depends on `USBKit`
  **directly** (in addition to `WattlyKit`).
- Swift 6 strict concurrency: snapshot types are `Sendable`; reader/scanner are value
  types or `@unchecked Sendable` lock-based if they hold IOKit handles.
```
