# Architecture

## Overview

Aidente is structured as a layered Swift Package with strict module boundaries. Each layer has a single responsibility and communicates through well-defined interfaces.

```mermaid
flowchart TB
    subgraph App["Aidente · SwiftUI menu bar app"]
        direction LR
        AVM["AppViewModel\nMenuBar"]
        Prefs["Preferences\nInsightsTab"]
        SA["SmartAlerts\nNotif.Mgr"]
    end

    subgraph Kit["AidenteKit · core logic"]
        direction LR
        CLC["ChargeLimitCtrl\nWriteVerifier"]
        CC["CalibrationCtrl\nPreconditions"]
        BH["BatteryHistory\nChargeOverride"]
        HC[HelperClient]
        HD[HardwareDetector]
        RMD[RecommendedMD]
    end

    subgraph HW["Hardware Abstraction"]
        direction LR
        BK["BatteryKit\nIOPowerSources · IORegistry\nPowerSourceMon · SleepWakeHandler"]
        SK["SMCKit\nSMCClient"]
    end

    subgraph CLayer["C Layer"]
        CSMC["CSMCKit\nsmc.h · smc.c"]
    end

    subgraph Kernel["macOS Kernel"]
        IOKit[IOKit]
    end

    subgraph Helper["AidenteHelper · privileged daemon"]
        direction LR
        HS[HelperService]
        WD[Watchdog]
        AL[AuditLog]
        ST[ShutdownTracker]
    end

    App --> Kit
    Kit --> HW
    SK --> CLayer
    SK --> Kernel
    CLayer --> Kernel
    BK --> Kernel
    Helper --> Kit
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

```mermaid
flowchart TB
    A["sysctlbyname(machdep.cpu.brand_string) → Apple M4\nsysctlbyname(hw.model) → Mac16,8"]
    A --> B[classifyChip]
    B --> C["ChipFamily: .m4\nSupport: .partial\nKeys: CH0C, CH0B, CH0I"]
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

```mermaid
flowchart TB
    Start["inhibitCharging(enabled: true)"]
    Start --> XPC["XPC: setInhibitCharging(true)"]
    Start --> Delay[500ms delay]
    Delay --> Read1["readSMCKey(CH0C)"]
    Read1 --> Match1{Match?}
    Match1 -->|Yes| Full1["✅ confidence = .full"]
    Match1 -->|No| Retry[Retry 500ms]
    Retry --> Read2["readSMCKey(CH0C)"]
    Read2 --> Match2{Match?}
    Match2 -->|Yes| Full2["✅ confidence = .full"]
    Match2 -->|No| Degraded["⚠️ confidence = .degraded"]
    Degraded --> Recovery["Recovery timer\nevery 60s re-verify"]
    Recovery --> Verified{Verified?}
    Verified -->|Yes| Promote["✅ promote to .full"]
    Verified -->|"No + >10min"| Notify["⚠️ Send notification"]
```

**`ControlConfidence`:** `.full` / `.degraded` / `.observational`

**Thread safety:** `@unchecked Sendable` with `NSLock`.

#### CalibrationController

Automated three-phase battery calibration state machine.

```mermaid
stateDiagram-v2
    [*] --> Preconditions: User starts calibration
    Preconditions --> Phase1: All met ✓
    Preconditions --> Failed: Not met ✗
    Failed --> [*]: Show in CalibrationView

    state Phase1 {
        direction LR
        [*] --> Charging1: setInhibitCharging(false)
        Charging1 --> [*]: percent >= 100
    }

    state Phase2 {
        direction LR
        [*] --> Discharging: setInhibitCharging(true) + IOPMAssertion
        Discharging --> [*]: percent <= 10
        Discharging --> Abort: AC lost / temp>45 / thermal critical
    }

    state Phase3 {
        direction LR
        [*] --> Charging3: Release assertion + setInhibitCharging(false)
        Charging3 --> [*]: percent >= 100
    }

    Phase1 --> Phase2: Charge to 100%
    Phase2 --> Phase3: Discharge to floor
    Phase3 --> Complete: Recharge to 100%
    Complete --> [*]: resetToDefault() + restore user limit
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

```mermaid
sequenceDiagram
    participant App as Aidente App (user space)
    participant Helper as AidenteHelper (root, launchd)

    Note over App: HelperClient / NSXPCConnection / WriteVerifier
    Note over Helper: HelperService / SMCClient / Watchdog / AuditLog

    App->>Helper: NSXPCConnection (.privileged)
    Helper-->>App: Protocol v3

    loop Every 10s
        App->>Helper: heartbeat()
        Helper-->>App: ack
    end

    App->>Helper: setInhibitCharging(enabled)
    Helper->>Helper: SMCClient.write(CH0C)
    Helper-->>App: success / error

    App->>Helper: readSMCKey("CH0C")
    Helper-->>App: value (verify write)

    Note over Helper: Watchdog resets if no heartbeat for 30s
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

```mermaid
flowchart TB
    PSM["PowerSourceMonitor\n(IOKit push notifications)"]
    PSM --> AVM["AppViewModel\n.batteryStatus = status"]
    PSM --> CLC["ChargeLimitController\n.evaluate(status)"]

    AVM --> Views[SwiftUI views update]
    AVM --> BHist["BatteryHistory\n.recordSample() 1x/day"]
    AVM --> SmartA["SmartAlerts\n.evaluate()"]
    AVM --> COE[checkChargeOverrideExpiry]

    CLC --> Heat["Heat check\n(priority)"]
    CLC --> Limit["Limit check\n(sailing or hysteresis)"]
    Heat --> Action["inhibitCharging()\nresumeCharging()"]
    Limit --> Action

    Action --> XPC["XPC: setInhibitCharging"]
    Action --> WV["WriteVerifier\n.scheduleVerification()"]

    CLC --> Publish[publishState]
    Publish --> CS["AppViewModel\n.controlState"]
```

### Charge control (Apple Silicon)

```mermaid
flowchart TB
    User["User sets 80% limit\n(sailing mode, spread=5)"]
    User --> CLC["ChargeLimitController\nevaluates on every power event"]

    CLC --> High["currentPercent >= 80"]
    CLC --> Low["currentPercent <= 75"]

    High --> Inhibit["XPC: setInhibitCharging(true)"]
    Inhibit --> V1["500ms later: readSMCKey(CH0C)\n→ verify 0x01"]

    Low --> Resume["XPC: setInhibitCharging(false)"]
    Resume --> V2["500ms later: readSMCKey(CH0C)\n→ verify 0x00"]
```

### Calibration flow

```mermaid
flowchart TB
    Start[User starts calibration]
    Start --> Check{checkPreconditions\nall met?}
    Check -->|No| Fail[Return failures\nshow in CalibrationView]
    Check -->|Yes| P1

    subgraph P1["Phase 1: Charge to 100%"]
        P1a["setInhibitCharging(false)\nMonitor: percent >= 100"]
    end

    subgraph P2["Phase 2: Discharge to 10%"]
        P2a["setInhibitCharging(true)\nIOPMAssertion (prevent sleep)\nMonitor: percent <= 10"]
        P2b["Abort if: AC lost,\ntemp>45, thermal critical"]
        P2a -.-> P2b
    end

    subgraph P3["Phase 3: Recharge to 100%"]
        P3a["Release sleep assertion\nsetInhibitCharging(false)\nMonitor: percent >= 100"]
    end

    P1 --> P2
    P2 --> P3
    P3 --> Done["Complete: resetToDefault()\nrestore user's charge limit"]
```

## Module Dependency Graph

```mermaid
flowchart TB
    App["Aidente\n(menu bar app)"]
    Helper["AidenteHelper\n(daemon)"]

    App --> AK[AidenteKit]
    Helper --> AK

    AK -->|"@_exported"| BK[BatteryKit]
    AK -->|"@_exported"| SK[SMCKit]
    AK --> Found["Foundation\n(system)"]

    BK --> IOKit1["IOKit\n(system)"]
    SK --> CSMC[CSMCKit]
    SK --> IOKit2["IOKit\n(system)"]
    CSMC --> IOKit3["IOKit\n(system)"]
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
