# Architecture

## Overview

Aidente is structured as a layered Swift Package with strict module boundaries. Each layer has a single responsibility and communicates through well-defined interfaces.

```
┌─────────────────────────────────────────────────────────────┐
│  Aidente (SwiftUI menu bar app)                             │  ← user-facing
│  ┌────────────┐ ┌──────────────┐ ┌────────────┐            │
│  │ AppViewModel│ │ Preferences  │ │ SmartAlerts│            │
│  │ MenuBar    │ │ InsightsTab  │ │ Notif.Mgr  │            │
│  └────────────┘ └──────────────┘ └────────────┘            │
├─────────────────────────────────────────────────────────────┤
│  AidenteKit                                                 │  ← core logic
│  ┌────────────────┐ ┌──────────────────┐ ┌───────────────┐ │
│  │ChargeLimitCtrl │ │CalibrationCtrl   │ │ BatteryHistory│ │
│  │ WriteVerifier  │ │ Preconditions    │ │ ChargeOverride│ │
│  ├────────────────┤ ├──────────────────┤ ├───────────────┤ │
│  │ HelperClient   │ │ HardwareDetector │ │ RecommendedMD │ │
│  └────────────────┘ └──────────────────┘ └───────────────┘ │
├──────────────────┬──────────────────────────────────────────┤
│  BatteryKit      │  SMCKit                                  │  ← hardware
│  (IOPowerSources │  (SMCClient)                             │
│   + IORegistry)  │                                          │
│  PowerSourceMon  │                                          │
│  SleepWakeHandler│                                          │
├──────────────────┼──────────────────────────────────────────┤
│                  │  CSMCKit                                  │  ← C layer
│                  │  (smc.h / smc.c)                          │
├──────────────────┴──────────────────────────────────────────┤
│  IOKit (macOS system framework)                             │  ← kernel
└─────────────────────────────────────────────────────────────┘

┌──────────────────┐
│  AidenteHelper   │  ← privileged daemon (root, launchd)
│  HelperService   │
│  Watchdog        │
│  AuditLog        │
│  ShutdownTracker │
└──────────────────┘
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

Reads battery information from two IOKit sources and merges them into a single `BatteryStatus` struct. Also provides event-driven power monitoring.

**Files:** `BatteryReader.swift`, `BatteryStatus.swift`, `PowerSourceMonitor.swift`, `SleepWakeHandler.swift`

**Data sources (priority order):**

1. **IORegistry (preferred)** — queries `AppleSmartBattery` IOService directly. Returns raw mAh values, temperature in centidegrees, voltage in mV, signed amperage. Richer and more accurate.

2. **IOPowerSources (fallback)** — high-level `IOPSCopyPowerSourcesInfo` API. Returns percentage, charging state, time estimates. Less detailed but always available.

The reader prefers IORegistry values and falls back to IOPowerSources when a field is nil.

**PowerSourceMonitor** — uses `IOPSNotificationCreateRunLoopSource` plus `IOServiceAddMatchingNotification` for push-based battery change notifications. Emits `PowerEvent` (`.acConnected`, `.acDisconnected`, `.chargingStateChanged`, `.batteryLevelChanged`).

**SleepWakeHandler** — listens for `willSleepNotification` / `didWakeNotification` to pause/resume charge control.

**Unit conversions applied:**
- Temperature: centidegrees / 100 → Celsius
- Voltage: millivolts / 1000 → Volts
- Percent: `rawCurrent / rawMax * 100` (when raw values available)

**No privileges required** — IORegistry battery reads work without root.

### AidenteKit

Core logic layer. Re-exports BatteryKit and SMCKit so consumers only need one import.

#### HardwareDetector

Classifies the current Mac by chip family and determines supported SMC keys.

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

Detection priority: CPU brand string first (exact match for M4/M3/M2/M1/Intel), then fallback to model identifier regex.

**Key types:** `HardwareInfo`, `ChipFamily`, `HardwareSupport`, `SMCKeySet`

#### HelperClient

XPC client for communicating with the privileged helper daemon. Provides async Swift API wrapping the `@objc` XPC protocol.

**Thread safety:** `@unchecked Sendable` with `NSLock`. Manages connection lifecycle, heartbeat timer (10s interval), and proxy creation.

**API:** `getStatus()`, `setChargeLimit()`, `setInhibitCharging()`, `resetToDefault()`, `readSMCKey()`, `getVersion()`, `getAuditLog()`, `readSMCKeyValues()`, `getHelperDiagnostics()`, `prepareForUninstall()`

#### ChargeLimitController

Wires `PowerSourceMonitor` → evaluation logic → `HelperClient` for charge control.

**Modes:**
- **Normal hysteresis** — stops at `limit`, resumes at `limit - buffer` (default buffer=2%)
- **Sailing mode** — floats in a wider range (e.g. 75–80%) to reduce micro-cycles
- **Heat protection** — inhibits charging when temperature exceeds threshold or thermal state is serious/critical

**States:** `.disabled` / `.monitoring` / `.paused`

**Write verification:** After every `setInhibitCharging` call, the integrated `WriteVerifier` reads back the SMC key to confirm the value was accepted.

**Sleep/wake:** Pauses on sleep, re-evaluates on wake with adaptive re-verify (immediate + 5s + 7s).

**Thread safety:** `@unchecked Sendable` with `NSLock`.

#### WriteVerifier

Post-write verification and confidence tracking.

```
inhibitCharging(enabled: true)
        │
        ├─→ XPC: setInhibitCharging(true)
        │
        └─→ 500ms later: readSMCKey("CH0C")
              │
              ├─ Match? → confidence = .full
              │
              └─ Mismatch? → retry once (500ms)
                    │
                    ├─ Match? → confidence = .full
                    └─ Still mismatch? → confidence = .degraded
                          │
                          └─→ Recovery timer: every 60s re-verify
                               If verified → promote to .full
                               If degraded >10min → notification
```

**`ControlConfidence`:** `.full` / `.degraded` / `.observational`

**Thread safety:** `@unchecked Sendable` with `NSLock`.

#### CalibrationController

Automated three-phase battery calibration state machine.

```
Phase 1: Charge to 100%  →  Phase 2: Discharge to floor  →  Phase 3: Recharge to 100%
     (allow charging)         (inhibit + prevent sleep)        (allow charging)
```

**Preconditions (enforced before start and continuously during):**
- AC connected
- Temperature < 40C
- Thermal state nominal/fair
- Battery health > 70%

**Crash recovery:** State persists to `~/Library/Application Support/Aidente/calibration-state.json`. On app restart, `resumeIfNeeded()` continues the cycle.

**Sleep prevention:** IOPMAssertion during discharge phase.

**Thread safety:** `@unchecked Sendable` with `NSLock`.

#### BatteryHistory

Collects daily battery samples and provides trend analytics.

**Data:** `BatterySample` — date, maxCapacity, designCapacity, cycleCount, healthPercent.

**Storage:** `~/Library/Application Support/Aidente/battery-history.json` (365-day rolling window).

**Analytics:** `healthDelta(days:)`, `cyclesDelta(days:)`, `averageDailyHealthLoss()`

**Deduplication:** One sample per calendar day.

**Thread safety:** `@unchecked Sendable` with `NSLock`. Singleton via `BatteryHistory.shared`.

#### ChargeOverride

Temporary charge override with JSON persistence.

**Fields:** `expiresAt`, `previousLimit`

**Storage:** `~/Library/Application Support/Aidente/charge-override.json`

**Lifecycle:** Create → save → check expiry in monitoring callback → restore previous limit on expiry or cancel.

#### RecommendedModeDefaults

Static constants for the "Recommended Battery Care" toggle: limit=80, sailing=on, spread=5, heat=on@35C, floor=20.

### AidenteHelper

Privileged daemon running as root via launchd. Performs all SMC writes.

**Files:** `main.swift`, `HelperDelegate.swift`, `HelperService.swift`, `Watchdog.swift`, `AuditLog.swift`, `ShutdownTracker.swift`

#### HelperService

Implements `AidenteHelperProtocol`. All SMC writes go through this class.

**Rate limiting:** 5s minimum between writes (global, via `NSLock`).

**Operations:**
- `getStatus` — reads battery data via `BatteryReader`
- `setChargeLimit` — writes BCLM (Intel) with -3 overshoot adjustment
- `setInhibitCharging` — writes CH0C/CH0B with pre-read logging
- `readSMCKey` — reads a single key byte (for write verification)
- `resetToDefault` — resets all known keys to safe values
- `readSMCKeyValues` — reads all detected keys (for diagnostics)
- `getHelperDiagnostics` — returns shutdown status, uptime, model info
- `prepareForUninstall` — resets keys + deletes audit logs

#### Watchdog

Heartbeat-based crash detection. If no heartbeat received from the app within 30s, resets charging to defaults. Prevents stuck inhibited state if the app crashes.

#### AuditLog

Ring buffer of last 1000 entries stored in `~/Library/Logs/Aidente/audit.log`. Thread-safe.

#### ShutdownTracker

Detects clean vs unclean shutdown via marker file. Reports status in diagnostics.

### Aidente (SwiftUI App)

Menu bar app with no Dock icon (`LSUIElement = true`).

#### AppViewModel

`@MainActor`, `ObservableObject`. Central state manager.

**Responsibilities:**
- Battery monitoring (via `PowerSourceMonitor`)
- Charge control lifecycle (`ChargeLimitController`)
- Calibration lifecycle (`CalibrationController`)
- Recommended mode (applies `RecommendedModeDefaults`)
- Charge override (create/cancel/persist/expire)
- Battery history recording (delegates to `BatteryHistory.shared`)
- Smart alerts evaluation (delegates to `SmartAlerts.shared`)
- Helper daemon management (install/uninstall/version check)
- Diagnostics fetching (audit log, SMC keys, helper diagnostics)

**Persistence:** `@AppStorage` for all user settings.

#### Views

- **MenuBarPopover** — main popover (battery %, health ring with 30-day delta, charge limit slider, control status, confidence indicator)
- **StatsView** — detailed battery statistics
- **PreferencesView** — tabbed settings (General, Safety, Insights, Advanced, Diagnostics, About)
- **InsightsTab** — health trends, cycle count, capacity history, degradation estimates
- **CalibrationView** — calibration progress with phase indicators and precondition failures
- **MenuBarIcon** — dynamic SF Symbol reflecting battery state

#### SmartAlerts

Rate-limited contextual alerts. Each alert type fires at most once per 24 hours. Checks: high cycles (>900), low health (<80%), high temp (>40C), rapid degradation (>2% in 90 days).

**Thread safety:** `@unchecked Sendable` with `NSLock`. Singleton.

#### NotificationManager

Thin wrapper around `UNUserNotificationCenter`. Notification types:
- Charge limit reached
- Heat protection triggered/cleared
- Calibration phase changes, completion, abort
- Control degraded/recovered
- Smart alerts
- Version mismatch

## XPC Architecture

```
┌──────────────────┐    XPC (Mach)    ┌──────────────────┐
│  Aidente App     │ ←──────────────→ │  AidenteHelper    │
│  (user)          │                  │  (root, launchd)  │
│                  │                  │                    │
│  HelperClient    │   protocol v3   │  HelperService     │
│  NSXPCConnection │                  │  NSXPCListener     │
│  .privileged     │                  │  SMCClient         │
│                  │  heartbeat 10s  │  Watchdog 30s      │
│  WriteVerifier   │ ─────────────→  │  AuditLog          │
│  (readSMCKey)    │                  │  ShutdownTracker   │
└──────────────────┘                  └──────────────────┘
```

**Protocol:** `AidenteHelperProtocol` (version 3)
- `getStatus(reply:)`
- `setChargeLimit(percent:reply:)`
- `setInhibitCharging(enabled:reply:)`
- `resetToDefault(reply:)`
- `readSMCKey(key:reply:)` — for write verification
- `heartbeat(reply:)`
- `getVersion(reply:)`
- `getAuditLog(count:reply:)`
- `readSMCKeyValues(reply:)`
- `getHelperDiagnostics(reply:)`
- `prepareForUninstall(reply:)`

**Authentication:** Both sides verify peer code signature.
**Safety:** Watchdog resets charging if app heartbeat missing for 30s.

## Data Flow

### Battery monitoring → UI

```
PowerSourceMonitor (IOKit push notifications)
      │
      ├─→ AppViewModel.batteryStatus = status
      │     ├─→ SwiftUI views update
      │     ├─→ BatteryHistory.recordSample()  (1x/day)
      │     ├─→ SmartAlerts.evaluate()
      │     └─→ checkChargeOverrideExpiry()
      │
      └─→ ChargeLimitController.evaluate(status:)
            ├─→ Heat check (priority)
            ├─→ Limit check (sailing or hysteresis)
            ├─→ inhibitCharging() / resumeCharging()
            │     ├─→ XPC: setInhibitCharging
            │     └─→ WriteVerifier.scheduleVerification()
            └─→ publishState() → AppViewModel.controlState
```

### Charge control (Apple Silicon)

```
User sets 80% limit (sailing mode, spread=5)
      │
      └─→ ChargeLimitController evaluates on every power event:
            │
            ├─ currentPercent >= 80 → inhibit charging
            │     ├─→ XPC: setInhibitCharging(enabled: true)
            │     └─→ 500ms later: readSMCKey("CH0C") → verify 0x01
            │
            └─ currentPercent <= 75 → resume charging
                  ├─→ XPC: setInhibitCharging(enabled: false)
                  └─→ 500ms later: readSMCKey("CH0C") → verify 0x00
```

### Calibration flow

```
User starts calibration
      │
      ├─ checkPreconditions() → all met?
      │     No → return failures, show in CalibrationView
      │     Yes ↓
      │
      ├─ Phase 1: Charge to 100%
      │     setInhibitCharging(false)
      │     Monitor: currentPercent >= 100 → transition
      │
      ├─ Phase 2: Discharge to 10%
      │     setInhibitCharging(true)
      │     IOPMAssertion (prevent sleep)
      │     Monitor: currentPercent <= 10 → transition
      │     Continuous safety: abort if AC lost, temp>45, thermal critical
      │
      ├─ Phase 3: Recharge to 100%
      │     Release sleep assertion
      │     setInhibitCharging(false)
      │     Monitor: currentPercent >= 100 → complete
      │
      └─ Complete: resetToDefault(), restore user's charge limit
```

## Module Dependency Graph

```
Aidente (menu bar app)
     └─ AidenteKit
          ├─ @_exported BatteryKit
          │       └─ IOKit (system)
          ├─ @_exported SMCKit
          │       ├─ CSMCKit
          │       │    └─ IOKit (system)
          │       └─ IOKit (system)
          └─ Foundation (system)

AidenteHelper (daemon)
     └─ AidenteKit (same as above)
```

All inter-module dependencies flow downward. No circular dependencies.

## Privilege Model

| Operation | Privilege | Module |
|---|---|---|
| Read battery stats (IORegistry) | None | BatteryKit |
| Read battery stats (IOPowerSources) | None | BatteryKit |
| Detect hardware model | None | AidenteKit |
| Open SMC connection | None | SMCKit |
| Read SMC keys | Root | AidenteHelper → SMCKit |
| Write SMC keys | Root | AidenteHelper → SMCKit |
| Verify SMC writes | Root (via XPC) | WriteVerifier → HelperClient |
| Record battery history | None | BatteryHistory |

The main app runs as the user. The helper runs as root via launchd. They communicate via XPC (`NSXPCConnection` with `.privileged` option).

## Persistence

| Data | Location | Format |
|---|---|---|
| User settings | UserDefaults (`@AppStorage`) | plist |
| Battery history | `~/Library/Application Support/Aidente/battery-history.json` | JSON |
| Calibration state | `~/Library/Application Support/Aidente/calibration-state.json` | JSON |
| Charge override | `~/Library/Application Support/Aidente/charge-override.json` | JSON |
| Audit log | `~/Library/Logs/Aidente/audit.log` | text, ring buffer |
| Smart alert cooldowns | UserDefaults | Date per key |
| Shutdown tracker | `/tmp/aidente-helper-running` | marker file |

## Concurrency Model

Aidente uses Swift 6 strict concurrency throughout.

| Class | Strategy | Reason |
|---|---|---|
| `SMCClient` | `@unchecked Sendable` + `NSLock` | Guards non-thread-safe IOKit C calls |
| `ChargeLimitController` | `@unchecked Sendable` + `NSLock` | Multiple dispatch sources write to shared state |
| `WriteVerifier` | `@unchecked Sendable` + `NSLock` | Timer callbacks + async verification |
| `CalibrationController` | `@unchecked Sendable` + `NSLock` | Power event callbacks + timer |
| `BatteryHistory` | `@unchecked Sendable` + `NSLock` | Singleton accessed from monitoring callback |
| `SmartAlerts` | `@unchecked Sendable` + `NSLock` | Singleton accessed from monitoring callback |
| `HelperClient` | `@unchecked Sendable` + `NSLock` | XPC connection management from multiple threads |
| `AppViewModel` | `@MainActor` | SwiftUI requires main-thread UI updates |

All callbacks from `@unchecked Sendable` controllers to `AppViewModel` are dispatched via `Task { @MainActor in ... }`.

## Key Design Decisions

**Why split CSMCKit and SMCKit?**
Swift Package Manager doesn't allow mixed C/Swift in a single target. CSMCKit is pure C, SMCKit is the Swift overlay.

**Why two data sources in BatteryReader?**
IORegistry gives raw mAh values and hardware-level detail (temperature, amperage). IOPowerSources gives user-facing values (time estimates, charging state as string). Merging both gives the most complete picture.

**Why `@unchecked Sendable` on lock-based classes?**
The underlying IOKit connection and shared mutable state aren't natively thread-safe, but we guard them with `NSLock`. Swift 6 strict concurrency requires either `Sendable` or actor isolation — `@unchecked Sendable` with manual locking is appropriate for performance-sensitive low-level code.

**Why post-write verification instead of trusting the write?**
macOS can silently override SMC writes via Optimized Battery Charging, `powerd`, thermal management, or competing apps. Verification detects this and gives the user honest feedback rather than a false sense of control.

**Why preconditions for calibration?**
Deep discharge on a degraded battery (<70% health) can cause voltage sag and unexpected shutdowns. Temperature and thermal checks prevent compounding heat damage. AC checks prevent mid-cycle power loss.

**Why JSON persistence instead of CoreData/SQLite?**
The data is small (365 daily samples, one calibration state, one override). JSON is human-readable, debuggable, and requires no migration infrastructure.

**Why rate-limited smart alerts?**
Chronic conditions (low health, high cycles) don't change minute-to-minute. Firing once per 24 hours prevents notification fatigue while still keeping the user informed.
