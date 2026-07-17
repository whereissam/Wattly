# USB-C Cable Capabilities — Design (Phase 1: WhatCable free tier)

**Date:** 2026-07-17
**Status:** Approved for planning (expanded scope)
**Inspiration:** [whatcable](https://github.com/darrylmorley/whatcable) (MIT, Darryl Morley) — a macOS menu bar app that tells you, in plain English, what each USB-C cable, charger, and device plugged into your Mac can actually do.

## Goal

A **Connections** tab in Wattly that shows one card per physical USB-C port and explains, in plain English, what's connected and how well it's working: a headline verdict, cable capability (speed / power / e-marker / brand), charging diagnostics (what's limiting charge speed), charger power levels, cable trust signals, and the connected USB device tree.

## Scope

**Phase 1 = WhatCable's entire free tier.** Everything a normal user sees. Broken out as Step 34 in `docs/todo.md`.

**Deferred to later phases (all WhatCable Pro), Step 35+:** live per-port power metering, cable history & e-marker fingerprinting, PD contract inspector / event trace, cable resistance estimation, port-health counters, liquid detection, CC advertisement level, Negotiation/Display diagnostics windows, DP alt-mode details, TUI dashboard & `--monitor` CLI, widget power sparkline, community cable-**model** database & "Add this cable". None of these are built in Phase 1.

## Non-negotiable constraints

- **Unprivileged only.** IORegistry + `system_profiler` reads. No root, no privileged helper, no new entitlements. Matches Wattly's `PowerTelemetry` pattern.
- **Apple Silicon.** The `AppleHPMInterface` USB-C controller data is Apple-Silicon-only. On Intel / older macOS, degrade to a friendly "Cable details aren't available on this Mac."
- **Graceful degradation.** Any missing registry key or absent e-marker becomes "unknown"/omitted in the UI — never a crash, never a fabricated value.
- **Non-alarming trust signals.** A trust warning states a fact ("vendor ID not in the USB-IF list"), never "fake/dangerous".
- **Swift 6 strict concurrency.** All snapshot types `Sendable`; IOKit-handle holders are value types or `@unchecked Sendable`.

## Data sources (all verified on this Apple Silicon Mac)

Correlated by **built-in USB-C port number** (parsed from `Description` = `Port-USB-C@N`):

1. **`AppleHPMInterfaceType10`** (one per port) — `TransportsSupported` (`CC`,`USB2`,`USB3`,`CIO`=Thunderbolt/USB4,`DisplayPort`), `ActiveCable` (Yes ⇒ e-marker chip), `OpticalCable`, `IOAccessoryUSBSuperSpeedActive`, `ConnectionActive`, `PlugOrientation`.
2. **`IOPortFeaturePowerSource`** — `PowerSourceOptions` PD profiles (`Max Current (mA)`, `Max Power (mW)`, `Voltage (mV)`), keyed by `ParentBuiltInPortNumber`. The set of charger power levels.
3. **`IOPortTransportComponentCCUSBPDSOP`** = connected **device** identity: `Vendor ID`, `Product ID`. **`…SOPp`** = **cable** e-marker: `Vendor ID`, `Product Type Description` ("Passive Cable"), and `Metadata.VDOs` (the Cable VDO array).
4. **`system_profiler -json SPThunderboltDataType`** — link speed per receptacle. **`SPUSBDataType`** — the USB device tree (name, manufacturer, speed, nesting).
5. **Bundled `usb.ids`** (USB-IF public vendor list) — maps a Vendor ID number → company name. Device/manufacturer *names* come free from the registry; only the *company name for a bare VID* needs this table.
6. **Wattly's existing adapter wattage** (`BatteryStatus.adapterWatts`) — for charging-bottleneck diagnostics.

Ground-truth fixtures are committed under `Tests/USBKitTests/Fixtures/`: `hpm.txt`, `powersource.txt`, `identity.txt`, `thunderbolt.json`, `usb.json`, and `cable-vdo-oracle.json` (raw VDO → decoded, from the WhatCable community database — the decoder's test oracle).

## Architecture

New Swift package target **`USBKit`** (peer to `BatteryKit`): `CIOKit → USBKit → WattlyKit → app`. Small single-responsibility units, each testable in isolation with fixtures/inline data (no unit test touches IOKit or spawns `system_profiler`):

| Unit | Responsibility |
|---|---|
| `USBModels` | Sendable data model (below) |
| `CableVDODecoder` | e-marker Cable VDO bitfield → speed/current/voltage/watts/type. Oracle-tested. |
| `VendorDatabase` | bundled `usb.ids` → `name(forVID:)` |
| `USBIdentityParser` | SOP / SOP′ nodes → cable & device VID/PID/type/VDOs |
| `TrustSignalEngine` | capability + identity → `[TrustSignal]` (unregistered VID, zeroed fields, out-of-spec) |
| `USBRegistryParser` | HPM + PowerSource dicts → transports, e-marker, PD profiles per port |
| `USBDeviceTreeParser` | `SPUSBDataType` JSON → nested `ConnectedDevice` tree |
| `ThunderboltTopologyParser` | `SPThunderboltDataType` JSON → link speed per receptacle |
| `ChargingDiagnostics` | PD profiles + adapter watts → bottleneck verdict |
| `HeadlineGenerator` | port state → one-line headline |
| `CapabilitySummarizer` | capability → plain-English detail lines |
| `IORegistryReader` (protocol + IOKit impl) | class name → `[[String:Any]]` |
| `SystemProfiling` (protocol + impl) | data type → `-json` `Data` |
| `USBConnectionScanner` | correlate all sources → `[USBPortStatus]` snapshot |

The `Connections` tab reads the snapshot through `AppViewModel` (existing convention).

## Data model (`USBModels`)

```
USBPortStatus            portNumber, name, plugOrientation, connectionActive,
                         headline: String,
                         cable: CableCapability?, charger: ChargerInfo?,
                         device: ConnectedDevice?, deviceTree: [ConnectedDevice],
                         diagnostics: [Diagnostic], trustSignals: [TrustSignal]
CableCapability          maxPowerWatts: Int?, dataSpeed: DataSpeed,
                         supportsThunderbolt, supportsDisplayPort, hasEMarker, isOptical,
                         eMarker: CableEMarker?
CableEMarker             vendorID: Int, productID: Int, vendorName: String?,   // "Unregistered" if unknown
                         productType: String?, rawVDO: UInt32?,
                         ratedCurrentAmps: Int?, ratedMaxVolts: Int?, ratedWatts: Int?,
                         isActive: Bool
ChargerInfo              systemReportedWatts: Int?, profiles: [PowerProfile], activeProfileIndex: Int?
PowerProfile             voltageMillivolts, currentMilliamps  (→ watts)
ConnectedDevice          name, manufacturer: String?, vendorID: Int?, speed: String?, children: [ConnectedDevice]
Diagnostic               kind: .charging|.speed|.display, severity: .good|.info|.warning,
                         title: String, detail: String
TrustSignal              severity: .info|.warning, title: String, detail: String
DataSpeed                usb2 | usb5Gbps | usb10Gbps | usb4Gen3_40 | usb4Gen4_80 | thunderbolt120 | unknown  (+ displayName)
```

### Cable VDO decoding
The e-marker's Passive/Active Cable VDO is a 32-bit bitfield encoding USB highest speed, VBUS current handling (3A/5A), max VBUS voltage (20/30/50V), and cable termination (passive/active). The exact bit layout is derived to satisfy `cable-vdo-oracle.json` — the ~23 real raw→decoded rows ARE the spec. Watt ceiling follows USB-PD: capped at 48V, so 50V×5A reports **240W**, not 250W.

### Charging diagnostics (bottleneck logic)
Given the active PD profile (what the Mac drew), the charger's max profile, the cable's rated watts, and Wattly's adapter watts:
- cable rated < charger max, and draw capped near cable rating → **"Cable is limiting charging speed"** (warning).
- draw ≈ charger max → **"Charging well at {W}W"** (good).
- draw < charger max but not cable-limited (battery full / idle) → **"Charging at {draw}W (charger can do up to {max}W)"** (info).
- battery at 100% → **"Battery full, not charging"** (info).

### Headline taxonomy
`Nothing connected` · `Charging · {W}W charger` (adds cable watts when the cable is the weak link) · `Thunderbolt / USB4` · `USB-C with video` / `Display connected` · `USB device` · `Slow USB device or charge-only cable`.

## UI — Connections tab

New `ConnectionsView` registered in `MainWindowView` (SF Symbol `cable.connector`). One `PortCard` per port:
- **Headline** (bold) + connection status.
- **Diagnostic cards** — coloured rows (good=green, info/warning) for charging / speed / display verdicts.
- **Cable trust banner** — orange, only when a `TrustSignal.warning` exists; non-alarming copy.
- **Cable details** — speed, power rating, e-marker present, manufacturer (+ "Unregistered").
- **Charger power levels** — every PD profile, active one highlighted.
- **Connected device / USB tree** — nested list with speeds.
- **"Show technical details" toggle** (`@AppStorage`) — reveals raw fields (VID/PID, raw VDO, transports).
- Empty ports: "Nothing connected." Intel/older: "Cable details aren't available on this Mac."

`AppViewModel` gains `@Published var connections: [USBPortStatus]`; scan runs off the main actor (it spawns `system_profiler`), throttled (~5s) on the existing update loop and refreshed on wake; only the Sendable snapshot crosses back to the main actor.

## Onboarding
Extend the existing `SetupWizardView` with a menu-bar-vs-Dock-app choice (WhatCable's welcome screen). Do **not** build a separate onboarding flow — Wattly already has one (Step 21).

## Error handling & edge cases

| Situation | Behaviour |
|---|---|
| Missing registry key / field | field `nil`/omitted; UI states it plainly |
| No `AppleHPMInterface` nodes (Intel/older) | tab shows "Cable details aren't available on this Mac" |
| `system_profiler` slow/fails | skip topology & device tree; still render PD + transports + e-marker |
| Cable has no e-marker | show "Basic cable" — normal for everyday cables, not a warning |
| VID not in `usb.ids` | vendor name = "Unregistered" (+ a trust info signal) |
| Port with nothing connected | "Nothing connected"; no fabricated capabilities |

## Testing

`Tests/USBKitTests/` — every pure unit fixture-/inline-tested, no IOKit, no subprocess:
- `CableVDODecoder` iterated against **all** `cable-vdo-oracle.json` rows.
- `VendorDatabase` against a small bundled `usb.ids` slice (known + unregistered VIDs).
- `USBIdentityParser`, `USBRegistryParser`, `USBDeviceTreeParser`, `ThunderboltTopologyParser` against inline dicts / committed JSON fixtures.
- `TrustSignalEngine`, `ChargingDiagnostics`, `HeadlineGenerator`, `CapabilitySummarizer` — exact output assertions per case.
- `USBConnectionScanner` with stub reader + stub profiler → full `USBPortStatus` correlation incl. DataSpeed derivation.
The real `IORegistryReader` / `SystemProfilerRunner` are exercised end-to-end by the `wattly connections` CLI command on hardware (not unit-tested).

## Build notes
- `Package.swift`: add `USBKit` target (dep `CIOKit`) + `USBKitTests` (resources: `Fixtures`); `WattlyKit` depends on `USBKit`; app & CLI `import USBKit`.
- Bundle `usb.ids` (or a curated subset) as a `USBKit` resource via `resources: [.process(...)]`; parse the vendor lines lazily.
- Layering & concurrency per Global Constraints.
