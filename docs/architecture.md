# Architecture

## Overview

Aidente is structured as a layered Swift Package with strict module boundaries. Each layer has a single responsibility and communicates through well-defined interfaces.

```
┌─────────────────────────────────────────────────┐
│  aidente-cli / Aidente (menu bar app)           │  ← user-facing
├─────────────────────────────────────────────────┤
│  AidenteKit                                     │  ← core logic
│  ┌──────────────────┐  ┌──────────────────────┐ │
│  │ HardwareDetector  │  │ BatteryControlService│ │
│  └──────────────────┘  └──────────────────────┘ │
├──────────────────┬──────────────────────────────┤
│  BatteryKit      │  SMCKit                      │  ← hardware abstraction
│  (IOPowerSources │  (SMCClient)                 │
│   + IORegistry)  │                              │
├──────────────────┼──────────────────────────────┤
│                  │  CSMCKit                      │  ← C layer
│                  │  (smc.h / smc.c)              │
├──────────────────┴──────────────────────────────┤
│  IOKit (macOS system framework)                 │  ← kernel
└─────────────────────────────────────────────────┘
```

## Modules

### CSMCKit (C)

Pure C interface to the AppleSMC kernel service. Talks to the SMC chip via `IOConnectCallStructMethod` on IOKit selector 2 (`kSMCHandleYPCEvent`).

**Files:** `smc.h`, `smc.c`

**Responsibilities:**
- Open/close connection to `AppleSMC` IOService
- Read SMC key metadata (data type, size)
- Read/write raw SMC key bytes
- Enumerate SMC keys by index

**Key implementation detail:** All SMC keys are 4-character FourCC codes stored as big-endian `uint32`. The C layer converts between string and integer representations.

**Thread safety:** None — callers must synchronize.

### SMCKit (Swift)

Swift wrapper around CSMCKit. Adds type safety, error handling, and thread safety via `NSLock`.

**Files:** `SMCClient.swift`

**Public types:**
- `SMCClient` — main entry point. Opens connection on init, closes on deinit.
- `SMCValue` — immutable snapshot of a key's data (key name, type, size, bytes).
- `SMCError` — typed errors with human-readable descriptions.

**Thread safety:** `@unchecked Sendable` with `NSLock` guarding all C calls.

### BatteryKit

Reads battery information from two IOKit sources and merges them into a single `BatteryStatus` struct.

**Files:** `BatteryReader.swift`, `BatteryStatus.swift`

**Data sources (priority order):**

1. **IORegistry (preferred)** — queries `AppleSmartBattery` IOService directly. Returns raw mAh values, temperature in centidegrees, voltage in mV, signed amperage. Richer and more accurate.

2. **IOPowerSources (fallback)** — high-level `IOPSCopyPowerSourcesInfo` API. Returns percentage, charging state, time estimates. Less detailed but always available.

The reader prefers IORegistry values and falls back to IOPowerSources when a field is nil.

**Unit conversions applied:**
- Temperature: centidegrees / 100 → Celsius
- Voltage: millivolts / 1000 → Volts
- Percent: `rawCurrent / rawMax * 100` (when raw values available)
- ManufactureDate: 16-bit bitfield → `Date` (bits 0-4 = day, 5-8 = month, 9-15 = year + 1980)

**No privileges required** — IORegistry battery reads work without root.

### AidenteKit

Core logic layer. Re-exports BatteryKit and SMCKit so consumers only need one import.

**Files:** `HardwareDetector.swift`, `BatteryControlService.swift`, `Exports.swift`

**HardwareDetector** — classifies the current Mac:

```
sysctlbyname("machdep.cpu.brand_string")  →  "Apple M4"
sysctlbyname("hw.model")                  →  "Mac16,8"
                    ↓
            classifyChip()
                    ↓
        ┌───────────────────────┐
        │ ChipFamily: .m4       │
        │ Support: .partial     │
        │ Keys: CH0C, CH0B, CH0I│
        └───────────────────────┘
```

Detection priority: CPU brand string first (exact match for M4/M3/M2/M1/Intel), then fallback to model identifier regex (`Mac(\d+),` → map number to generation).

**BatteryControlService** — protocol with two implementations:

| | DryRun | Live |
|---|---|---|
| `getStatus()` | Reads real battery data | Reads real battery data |
| `setChargeLimit()` | Logs what it would write | Writes BCLM (Intel) or throws `requiresActiveControl` (AS) |
| `setInhibitCharging()` | Logs | Writes CH0C |
| `resetToDefault()` | Logs | Writes all keys to default |

### aidente-cli

CLI prototype for Step 0 feasibility testing. Wires all modules together and prints diagnostics.

**Sections:**
1. Hardware detection results
2. Battery status (IOKit)
3. SMC key probe (reads battery-related keys, requires root)
4. Dry-run simulation (simulates charge limit + inhibit + reset)
5. IORegistry property dump (diagnostic)

## Data Flow

### Reading battery status (no privileges needed)

```
BatteryReader.readStatus()
      │
      ├─→ IORegistry: IOServiceGetMatchingService("AppleSmartBattery")
      │     IORegistryEntryCreateCFProperty() for each key
      │     Returns: raw mAh, centidegrees, mV, mA, booleans
      │
      ├─→ IOPowerSources: IOPSCopyPowerSourcesInfo()
      │     Returns: percent, charging state, time estimates
      │
      └─→ Merge (prefer IORegistry, fallback IOPowerSources)
            Apply unit conversions
            Return BatteryStatus
```

### Reading/writing SMC keys (requires root)

```
SMCClient.readKey("CH0C")
      │
      ├─ NSLock.lock()
      ├─ smc_read_key(conn, "CH0C", &val)
      │    ├─ fourcc_to_uint32("CH0C") → 0x43483043
      │    ├─ smc_get_key_info() → { dataSize: 1, dataType: "ui8 " }
      │    ├─ IOConnectCallStructMethod(conn, 2, input, output)
      │    └─ memcpy output.bytes → val.bytes
      ├─ NSLock.unlock()
      └─ Return SMCValue { key: "CH0C", dataType: "ui8 ", bytes: [0x00] }
```

### Charge control (future: via XPC helper)

```
User sets 80% limit
      │
      ├─ Intel path:
      │    Write BCLM = 77 (80 - 3 for overshoot)
      │    Hardware enforces limit, persists across sleep/reboot
      │
      └─ Apple Silicon path:
           Background loop:
             IOPSNotificationCreateRunLoopSource → power event
             If currentPercent >= 80: write CH0C = 0x01 (inhibit)
             If currentPercent <= 78: write CH0C = 0x00 (resume)
             Hysteresis buffer: 2%
```

## Module Dependency Graph

```
aidente-cli
     └─ AidenteKit
          ├─ @_exported BatteryKit
          │       └─ IOKit (system)
          ├─ @_exported SMCKit
          │       ├─ CSMCKit
          │       │    └─ IOKit (system)
          │       └─ IOKit (system)
          └─ Foundation (system)
```

All inter-module dependencies flow downward. No circular dependencies.

## Privilege Model

| Operation | Privilege | Module |
|---|---|---|
| Read battery stats (IORegistry) | None | BatteryKit |
| Read battery stats (IOPowerSources) | None | BatteryKit |
| Detect hardware model | None | AidenteKit |
| Open SMC connection | None | SMCKit |
| Read SMC keys | Root | SMCKit → CSMCKit |
| Write SMC keys | Root | SMCKit → CSMCKit |

This is why the privileged helper daemon (Step 1) exists: the main app runs as the user, the helper runs as root via launchd, and they communicate via XPC.

## Future: XPC Architecture (Step 1)

```
┌──────────────┐    XPC (Mach)    ┌──────────────────┐
│  Aidente App │ ←──────────────→ │  AidenteHelper    │
│  (user)      │                  │  (root, launchd)  │
│              │                  │                    │
│  SMAppService│                  │  NSXPCListener     │
│  .register() │                  │  SMCClient          │
│              │                  │  Watchdog timer    │
│  NSXPCConn   │                  │  Audit log         │
│  .privileged │                  │                    │
└──────────────┘                  └──────────────────┘

Protocol: AidenteHelperProtocol
  - getStatus(reply:)
  - setChargeLimit(percent:reply:)
  - setInhibitCharging(enabled:reply:)
  - resetToDefault(reply:)

Authentication: Both sides verify peer code signature.
Safety: Watchdog resets charging if app heartbeat missing for 30s.
```

## Key Design Decisions

**Why split CSMCKit and SMCKit?**
Swift Package Manager doesn't allow mixed C/Swift in a single target. CSMCKit is pure C, SMCKit is the Swift overlay.

**Why two data sources in BatteryReader?**
IORegistry gives raw mAh values and hardware-level detail (temperature, amperage). IOPowerSources gives user-facing values (time estimates, charging state as string). Merging both gives the most complete picture.

**Why DryRun and Live implementations?**
The app can show "what would happen" without SMC writes. This is useful for: first-launch experience, unsupported hardware, testing, and the "Dry Run Mode" feature.

**Why `@unchecked Sendable` on SMCClient?**
The underlying IOKit connection isn't thread-safe, but we guard it with `NSLock`. Swift 6 strict concurrency requires either `Sendable` or actor isolation — `@unchecked Sendable` with manual locking is appropriate for a low-level wrapper.

**Why detect chip via CPU brand string instead of model identifier alone?**
Model identifiers are not stable across generations (MacBookPro → Mac transition). The CPU brand string directly contains "M1"/"M2"/etc. and is more reliable. Model identifier is the fallback.
