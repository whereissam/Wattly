# Development Todo

## Step 0: Feasibility & Test Harness

> Prove we can read battery data reliably and understand the SMC on the target machine before writing any UI or privileged code.

* [x] **Create Swift Package project structure**
  * `/Sources/CSMCKit/` — pure C SMC IOKit interface
  * `/Sources/SMCKit/` — Swift overlay for CSMCKit
  * `/Sources/BatteryKit/` — battery reading abstraction
  * `/Sources/AidenteKit/` — core logic (hardware detection, control service, dry-run)
  * `/Sources/aidente-cli/` — CLI prototype

* [x] **Build a CLI prototype that reads battery stats via IOKit**
  * Use `IOPSCopyPowerSourcesInfo()` → `IOPSCopyPowerSourcesList()` → `IOPSGetPowerSourceDescription()` to read:
    * `kIOPSCurrentCapacityKey` — current charge %
    * `kIOPSMaxCapacityKey` — current max capacity
    * `kIOPSDesignCapacityKey` — original design capacity
    * `kIOPSCycleCountKey` — cycle count
    * `kIOPSTemperatureKey` — battery temperature
    * `kIOPSIsChargingKey` — charging state
    * `kIOPSPowerSourceStateKey` — AC vs battery (`kIOPSACPowerValue` / `kIOPSBatteryPowerValue`)
  * Also read from IORegistry directly for richer data:
    ```
    IORegistryEntryFromPath(kIOMainPortDefault,
      "IOService:/AppleACPIPlatformExpert/SMB0/AppleECSMBusController/AppleSmartBatteryManager/AppleSmartBattery")
    ```
    * `AppleRawCurrentCapacity`, `AppleRawMaxCapacity` — raw mAh values
    * `VirtualTemperature` — temperature in centidegrees
    * `Voltage`, `InstantAmperage` — power metrics
    * `ManufactureDate` — 16-bit bitfield (bits 0-4 = day, 5-8 = month, 9-15 = years since 1980)

* [x] **Build SMC read wrapper (C + Swift bridge)**
  * Port minimal SMC read functions from open-source `smc.c` (smcFanControl / VirtualSMC)
  * Read known battery keys without writing:
    * Intel: `BCLM` (ui8, 0-100)
    * Apple Silicon: `CH0B`, `CH0C` (byte), `CH0I` (byte)
  * Detect chip family via `sysctlbyname("machdep.cpu.brand_string")` and `hw.model`

* [x] **Create hardware detection module**
  * Map `hw.model` → chip family (Intel / M1 / M2 / M3 / M4)
  * Map chip family → supported SMC keys
  * Return `supported` / `partial` / `unsupported` status

* [x] **Write a "dry-run" architecture for write calls**
  * Define a `BatteryControlService` protocol:
    ```swift
    protocol BatteryControlService {
        func getStatus() async throws -> BatteryStatus
        func setChargeLimit(percent: Int) async throws
        func setInhibitCharging(enabled: Bool) async throws
        func resetToDefault() async throws
    }
    ```
  * Implement `DryRunBatteryControlService` that logs intended writes without touching SMC
  * Implement `LiveBatteryControlService` that performs actual SMC writes (used later)

* [x] **Verify data on physical hardware**
  * Tested on Mac16,8 (Apple M4) — all IORegistry keys working
  * IOKit reads: percent, capacity, cycles, temperature, voltage, amperage all return data
  * SMC key reads (BCLM, CH0B, CH0C, CH0I): require root — confirms privileged helper is mandatory
  * ManufactureDate not returned on this model

---

## Step 1: Privileged Helper Tool (The Spine)

> Build a signed, minimal daemon that the main app communicates with via XPC. Most critical component — get it right before building UI.

* [x] **Set up `SMAppService` daemon registration (macOS 13+)**
  * Create launchd plist at `Contents/Library/LaunchDaemons/com.aidente.helper.plist`:
    ```xml
    <key>Label</key>
    <string>com.aidente.helper</string>
    <key>BundleProgram</key>
    <string>Contents/MacOS/AidenteHelper</string>
    <key>MachServices</key>
    <dict>
        <key>com.aidente.helper</key>
        <true/>
    </dict>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    ```
  * Register in app startup:
    ```swift
    let service = SMAppService.daemon(plistName: "com.aidente.helper.plist")
    try service.register()
    ```

* [x] **Implement XPC protocol**
  * Define shared protocol (used by both app and helper):
    ```swift
    @objc protocol AidenteHelperProtocol {
        func getStatus(reply: @escaping (Data?, Error?) -> Void)
        func setChargeLimit(percent: Int, reply: @escaping (Error?) -> Void)
        func setInhibitCharging(enabled: Bool, reply: @escaping (Error?) -> Void)
        func resetToDefault(reply: @escaping (Error?) -> Void)
    }
    ```

* [x] **Implement XPC listener in helper**
  ```swift
  let listener = NSXPCListener(machServiceName: "com.aidente.helper")
  // In delegate: verify peer code signature before accepting connection
  // Export AidenteHelperProtocol implementation
  ```

* [x] **Implement XPC client in app**
  ```swift
  let connection = NSXPCConnection(machServiceName: "com.aidente.helper", options: .privileged)
  connection.remoteObjectInterface = NSXPCInterface(with: AidenteHelperProtocol.self)
  ```

* [x] **Code signing setup**
  * Helper Info.plist: `SMAuthorizedClients` → `identifier "com.aidente.app" and anchor apple generic` (Resources/AidenteHelper-Info.plist)
  * App Info.plist: `SMPrivilegedExecutables` → `identifier "com.aidente.helper" and anchor apple generic` (build.sh generates)
  * Embed Info.plist into helper binary via `-sectcreate __TEXT __info_plist` linker flag in Package.swift
  * Sign helper separately from main app (build.sh `--sign` flag)

* [x] **Safety mechanisms in helper**
  * Watchdog timer: 30s heartbeat timeout → `resetToSafeState()` (Watchdog.swift)
  * Signal handlers: SIGTERM/SIGINT/SIGHUP → reset + exit (main.swift)
  * Refuses writes for unsupported hardware (HelperService.swift)
  * Rate limit: 5s minimum between SMC writes (HelperService.swift)
  * Audit log: ring buffer of last 1000 entries in `~/Library/Logs/Aidente/audit.log` (AuditLog.swift)
  * Resets to safe state on startup (in case previous run crashed mid-write)

* [x] **Harden hardware-side failsafe** *(strengthening)*
  * SIGKILL edge case covered: `resetToSafeState()` on startup handles unclean shutdown
  * SIGTERM handler calls `resetToSafeState()` as the very first action before any cleanup
  * `ShutdownTracker` records clean/unclean shutdown via marker file
  * `getHelperDiagnostics` XPC call exposes `lastShutdown` status in diagnostics export

* [x] **Helper lifecycle management**
  * `getVersion()` XPC call returns protocol version + hardware info
  * App can compare `kAidenteHelperProtocolVersion` to detect mismatch
  * Uninstall: `SMAppService.daemon(...).unregister()` + `resetToDefault()`

---

## Step 2: Core Logic (The Brain)

> Implement the charge control logic that ties power events to SMC writes.

* [x] **Power source notification handler (replace polling)**
  * `PowerSourceMonitor` in BatteryKit uses `IOPSNotificationCreateRunLoopSource`
  * Emits `PowerEvent`: `.acConnected`, `.acDisconnected`, `.chargingStateChanged`, `.batteryLevelChanged`
  * Tracks previous state to detect transitions (no duplicate events)
  * Reads full `BatteryStatus` on each event and passes to handler

* [x] **IORegistry push notifications** *(optimization — replace 30s polling fallback)*
  * Use `IOServiceAddMatchingNotification` with `kIOGeneralInterest` on the
    `AppleSmartBattery` service to receive push updates when battery properties change
  * This makes the app truly event-driven — only wakes the CPU when hardware reports
    a change in millivolts or percentage
  * Keep the 30s periodic re-check as a last-resort safety net, but it should rarely fire
  * Reduces energy impact of the app itself

* [x] **Charge limit controller**
  * `ChargeLimitController` in AidenteKit wires PowerSourceMonitor → HelperClient
  * Hysteresis: stops at `limit`, resumes at `limit - buffer` (default buffer=2%)
  * Configurable `hardFloor` (default 20%) — never discharges below this
  * Periodic 30s re-check while charging (catches missed IOKit notifications)
  * States: `.disabled` / `.monitoring` / `.paused`
  * Publishes `ChargeControlState` for UI consumption

* [x] **SMC write implementation (in helper)**
  * Implemented in Step 1 (`HelperService.swift`)
  * Intel: writes BCLM (adjusted -3 for overshoot)
  * Apple Silicon: writes CH0C (preferred) or CH0B (fallback) + CH0I for discharge
  * Rate limited (5s minimum between writes)

* [x] **Sleep/wake handler**
  * `SleepWakeHandler` in AidenteKit listens for `willSleepNotification` / `didWakeNotification`
  * On sleep: controller pauses, stops periodic checks, no SMC writes
  * On wake: 2s delay for IOKit to settle, then re-evaluates charge limit
  * Handles Apple Silicon CH0C reset during sleep via re-evaluation

* [x] **Adaptive re-verify on wake** *(strengthening — replace fixed 2s delay)*
  * macOS often resets `CH0C` during the first few seconds after wake
  * New wake sequence: evaluate immediately, re-check at 5s, final verify at 7s
  * Replaces fixed 2s delay with multi-step adaptive re-verification

* [x] **Battery state model**
  * `BatteryStatus` in BatteryKit — hardware readings (percent, capacity, cycles, temp, voltage, amperage, charging, AC)
  * `ChargeControlState` in AidenteKit — controller state (limit, inhibiting, active)
  * Separation: BatteryStatus is pure hardware data, ChargeControlState is app-level control state

---

## Step 3: UI Development (SwiftUI)

> Build a minimal, native-feeling menu bar app.

* [x] **Menu bar app wrapper**
  * `@main` App with `MenuBarExtra` + `.menuBarExtraStyle(.window)` (AidenteApp.swift)
  * Dynamic SF Symbol icon: battery level, charging bolt, limit-active circle (MenuBarIcon.swift)
  * AppViewModel drives all state via @Published + @AppStorage

* [x] **Popover — main view**
  * Large battery % display with health ring
  * Charge limit slider (20–100%, step 5) — disabled unless experimental mode on
  * "Pause Charging" toggle with unsupported hardware warning tooltip
  * Power source indicator (AC/Battery) with charging state
  * "Experimental" capsule badge on control features
  * Stats toggle + Settings link + Quit button in footer

* [x] **Popover — stats view**
  * Health: maxCapacity / designCapacity as % with detail row
  * Cycle count with "of ~1000 recommended" context
  * Temperature with color coding (green < 35C, yellow < 40C, red >= 40C)
  * Electrical detail in collapsible DisclosureGroup (voltage, current, power in watts)
  * Time to full / time remaining estimates

* [x] **Preferences window**
  * General: launch at login (SMAppService.mainApp), default charge limit picker
  * Safety: hard floor picker (10-30%), auto-reset on quit toggle
  * Advanced: experimental features toggle, helper install/uninstall, diagnostics export
  * About: hardware info, chip family, support level, helper version

* [x] **Permissions flow**
  * Install/uninstall helper via `SMAppService.daemon` in Advanced preferences tab
  * Helper status shown as Installed/Not Installed with version info
  * App runs fully in read-only mode when helper not installed (controls disabled)
  * checkHelperStatus() on preferences appear

* [x] **Helper install pre-flight UX** *(strengthening)*
  * Educational sheet shown before `register()` explains:
    * Background helper purpose
    * macOS "Background Items Added" notification is expected
    * How to remove via Settings → Advanced → Uninstall Helper
  * `installHelper()` shows sheet, `confirmInstallHelper()` performs registration

---

## Step 4: Safety, Logging & Diagnostics

> Make the app trustworthy and debuggable.

* [x] **Local audit log**
  * Ring buffer: last 1000 entries, stored in `~/Library/Logs/Aidente/`
  * Log format: `[timestamp] [source] [action] [key] [old_value] [new_value] [result]`
  * Viewable from Diagnostics tab in preferences (via `getAuditLog` XPC call)
  * `AuditLog.readEntries(count:)` for thread-safe reads

* [x] **Diagnostics export**
  * One-click "Export Diagnostics" button in Diagnostics tab → generates a `.txt` file with:
    * Hardware model + chip family + detected SMC key names
    * macOS version + build number
    * Battery snapshot (level, health, cycles, temp, voltage, amperage)
    * Charge control state
    * App settings dump
    * SMC key values (read via `readSMCKeyValues` XPC call)
    * Last 100 audit log entries
  * Paste-friendly for GitHub issues

* [x] **Enhanced diagnostics** *(strengthening)*
  * `ProcessInfo.processInfo.thermalState` captured in diagnostics export
  * Known Good Values reference table per chip family (Intel, M1–M4) compared against current values
  * `getHelperDiagnostics` XPC call returns `lastShutdown` (clean/unclean/first_run), uptime, SMC status
  * Helper diagnostics section added to export

* [x] **Error recovery**
  * Helper crash: launchd auto-restarts (`KeepAlive: true`), helper resets charging on startup
  * App crash: helper watchdog detects missing heartbeat, resets to default
  * Manual reset: "Reset Charging to Default" button in Advanced preferences with confirmation dialog
  * `prepareForUninstall` XPC call resets keys + deletes logs before helper unregister

* [x] **Dark mode**
  * All views use semantic SwiftUI colors (`.secondary`, `.green`, `.yellow`, `.red`, `.orange`, etc.)
  * SF Symbols for all icons (auto-adapt to appearance)

---

## Step 5: Distribution & QA

> Ship a trustworthy, installable artifact.

* [x] **Build script** (`scripts/build.sh`)
  * `swift build -c release`
  * Creates `.app` bundle with `Info.plist` (`LSUIElement = true`)
  * Copies binaries (Aidente + AidenteHelper) and launchd plist
  * Optional `--sign IDENTITY` for codesign (helper signed first, then app bundle)
  * Creates `.dmg` with drag-to-Applications symlink via `hdiutil`
  * Optional `--notarize` for `xcrun notarytool` submission + stapling

* [ ] **Code signing + notarization** *(requires Developer ID certificate)*
  * `./scripts/build.sh --release --sign "Developer ID Application: ..." --notarize`
  * Staple ticket to .dmg

* [x] **Installer**
  * .dmg with drag-to-Applications
  * First launch triggers helper install via `SMAppService`

* [x] **Uninstaller**
  * "Uninstall Helper & Reset" in Advanced preferences
  * Calls `prepareForUninstall()` (resets SMC keys + deletes audit logs)
  * Then `SMAppService.daemon(...).unregister()`
  * Disconnects helper client

* [x] **QA test scenarios**
  * Reboot while charge limit is active → verify charging resets
  * Kill helper process while charging → verify launchd restarts and resets
  * Rapidly switch between AC/battery (plug/unplug 10x in 30s) → no crash, no rapid SMC writes
  * Sleep/wake with limit reached → verify re-application on wake
  * Set limit to 100% → behaves as "no limit"
  * Set limit to 20% (minimum) → respects hard floor
  * Multi-user / fast user switching → helper serves all sessions correctly
  * Upgrade app version → helper version check, graceful re-register
  * Unsupported hardware → read-only mode, no writes, clear messaging
  * macOS update → verify helper survives, re-test SMC keys

---

## Step 6: Sailing Mode & Heat Protection

> Advanced charge control automations that go beyond a simple on/off limit.

* [x] **Implement "Sailing Mode" logic**
  * Instead of hard-stopping at a single limit, let the battery float in a range
  * Configuration:
    * `upperLimit` (e.g., 80%) — inhibit charging when reached
    * `lowerLimit` (e.g., 75%) — resume charging when dropped to this level
    * Default spread: 5% (configurable in preferences)
  * Logic:
    * If `currentPercent >= upperLimit` → inhibit charging
    * Do **not** resume charging until `currentPercent <= lowerLimit`
    * This reduces micro-charging cycles and SMC write frequency
  * Add `.sailing` state to `ChargeControlState` for UI indication
  * UI: show the sailing range visually on the battery ring / slider

* [x] **Heat protection trigger**
  * Monitor `VirtualTemperature` from IORegistry continuously
  * If `temperature > userThreshold` (default 35°C), immediately inhibit charging
    regardless of current battery percentage
  * Resume charging only when temperature drops below `userThreshold - 2°C` (hysteresis)
  * Also check `ProcessInfo.processInfo.thermalState` — if `.serious` or `.critical`,
    force-stop charging and show a warning in the popover
  * Configurable threshold in preferences (30°C – 45°C range, step 1°C)
  * Log all heat-triggered actions to audit log

* [x] **Live electrical data display**
  * Calculate live wattage: `Power (W) = Voltage (V) × Current (A)`
    * Fetch `Voltage` and `InstantAmperage` from IORegistry
    * Display in popover stats section with real-time updates
  * Health percentage: `(AppleRawMaxCapacity / AppleRawDesignCapacity) × 100`
  * Temperature display with color-coded indicator:
    * Green: < 35°C
    * Yellow: 35–40°C
    * Red: ≥ 40°C

---

## Step 7: Calibration Mode

> Automated full-cycle calibration to keep the battery gauge sensor accurate.

* [x] **Build calibration state machine**
  * Three-phase automated cycle:
    * **Phase 1 — Charge:** Force charge to 100% (override all limits, set BCLM/CH0C to allow full charge)
    * **Phase 2 — Discharge:** Inhibit charging, keep Mac awake, drain to target (default 10%)
    * **Phase 3 — Recharge:** Charge back to 100%, then re-apply user's normal charge limit
  * States: `.idle` / `.charging` / `.discharging` / `.recharging` / `.complete`
  * Persist calibration state to disk so it survives app/helper restarts mid-cycle
  * Estimated total time display (based on current wattage and capacity)

* [x] **Prevent sleep during calibration**
  * Use `IOPMAssertionCreateWithName` with `kIOPMAssertionTypePreventUserIdleSystemSleep`
    to keep Mac awake during discharge phase
  * Release assertion when calibration completes or is cancelled
  * Show a warning: "Your Mac will stay awake during calibration"
  * Handle lid-close (clamshell mode): detect via `IORegistryEntryCreateCFProperty`
    for `AppleClamshellState` — warn user that closing lid may interfere with discharge

* [x] **Calibration UI**
  * Progress indicator showing current phase + percentage
  * "Start Calibration" button (with confirmation dialog explaining the process)
  * "Cancel Calibration" button that safely resets to user's normal limit
  * Estimated time remaining for current phase
  * Recommend running calibration every 1–3 months via a notification

---

## Step 8: System Integration

> Make the app a first-class citizen of macOS automation.

* [x] **App Intents (Shortcuts integration)**
  * Implement `AppIntents` framework for Apple Shortcuts support
  * Intents to implement:
    * `SetChargeLimitIntent` — "Set Aidente charge limit to X%"
    * `GetBatteryStateIntent` — "Get battery status from Aidente" (returns level, health, temp)
    * `StartCalibrationIntent` — "Start Aidente battery calibration"
    * `ToggleChargingIntent` — "Pause/resume charging via Aidente"
  * Each intent includes proper parameter validation and error handling
  * Enables automation via Shortcuts, Siri, and Focus modes

* [x] **User notifications**
  * Notify when charge limit is reached ("Battery at 80% — charging paused")
  * Notify on heat protection trigger ("Charging paused — battery temperature high")
  * Notify when calibration phase transitions
  * Notify on helper version mismatch after app update
  * All notifications opt-in via preferences, using `UNUserNotificationCenter`

* [x] **Menu bar customization**
  * Option to show/hide percentage in menu bar icon
  * Configurable update interval for menu bar display (1s / 5s / 15s / 30s)
  * Option to show charging rate (wattage) in menu bar

---

## Step 9: Control Confidence & Write Verification

> Formalize the reliability of charge control and surface it to the user. Prevents support hell from silent OS overrides.

* [x] **Implement `ControlConfidence` model**
  * Enum representing how reliable current charge control is:
    ```swift
    enum ControlConfidence {
        case full          // hardware confirmed, writes verified
        case degraded      // fallback logic active or OS override detected
        case observational // read-only / advisory mode
    }
    ```
  * Published via `ChargeControlState` for UI consumption
  * Popover shows confidence as icon tint + tooltip:
    * Full: green — "Charging control active"
    * Degraded: yellow — "Charging control: degraded (macOS override detected)"
    * Observational: gray — "Read-only mode"

* [x] **Post-write verification**
  * After every SMC write, read back the key to verify the observable effect
  * If the written value doesn't match after a short delay (500ms), retry once
  * If still mismatched, downgrade `ControlConfidence` to `.degraded`
  * Log verification failures to audit log with before/after values
  * Detects: macOS Optimized Charging overrides, `powerd` heuristics,
    thermal pressure silently ignoring writes, competing apps (AlDente, etc.)

* [x] **Automatic confidence recovery**
  * Periodically (every 60s while degraded) re-attempt a write + verify cycle
  * If verification succeeds, promote back to `.full`
  * If degraded for >10 minutes, surface a notification:
    "Charge control may be overridden by macOS — check System Settings > Battery"

---

## Step 10: Calibration Safety & Recommended Mode

> Reduce misuse risk and make the app accessible to non-power-users.

* [x] **Calibration hard preconditions**
  * Before starting calibration, enforce all of:
    * AC adapter connected
    * Battery temperature < heat protection threshold
    * Thermal state is `.nominal` or `.fair` (not `.serious`/`.critical`)
    * Battery health > 70% (severely degraded batteries shouldn't be deep-cycled)
  * If any precondition fails, show specific reason and block start:
    "Calibration unavailable: battery temperature too high (38°C > 35°C threshold)"
  * Log: "Calibration aborted: unsafe conditions — [reason]"
  * Re-check preconditions continuously during calibration — abort if violated mid-cycle

* [x] **"Recommended Mode" toggle**
  * Single toggle in General preferences: "Recommended Battery Care"
  * When enabled, automatically applies safe defaults:
    * Charge limit: 80%
    * Sailing mode: on (spread: 5%)
    * Heat protection: on (threshold: 35°C)
    * Notifications: on
  * Disables manual discharge and calibration unless user explicitly opts in
  * Aimed at non-technical users who want value without tuning
  * Overrides revert to user's previous settings when toggled off

* [x] **Temporary charge override**
  * "Allow full charge until..." button in popover
  * Options: "Tomorrow morning" / "In 4 hours" / "Custom time"
  * Implementation:
    * Temporarily sets charge limit to 100%
    * Schedules auto-revert via `DispatchQueue.main.asyncAfter` + persisted timer
    * If app restarts during override, check persisted expiry and revert if past
  * Clearly logged in audit log: "Override started (expires: [time])" / "Override expired, limit restored to 80%"
  * Prevents the common pattern: disable limit → forget → battery sits at 100% for days

---

## Step 11: Battery Insights & Smart Alerts

> Turn raw data into actionable guidance without becoming noisy.

* [x] **Battery aging insights (read-only)**
  * Track and persist over time (Application Support JSON):
    * `AppleRawMaxCapacity` samples (daily)
    * Cycle count snapshots (daily)
    * Health percentage trend
  * Display in a new "Insights" section in the popover or preferences:
    * Health delta over last 30 / 90 days
    * Estimated full-charge equivalent cycles
    * Average temperature while charging
    * % of time spent above 90% charge
    * % of time with charging inhibited
  * No predictions or guarantees — purely observational data

* [x] **Smart contextual alerts**
  * Rare, actionable, and opt-in via preferences
  * Alert types:
    * "Battery has stayed above 90% for 6+ hours — consider enabling a charge limit"
    * "Charging paused due to heat — consider improving airflow"
    * "Health dropped 2% in last 3 months (within normal range)"
    * "Calibration hasn't been run in 3+ months"
  * Rate-limited: each alert type can fire at most once per 24 hours
  * All alerts dismissable and individually disableable

---

## Design Principles (Feature Freeze Guide)

> What Aidente is — and what it must never become.

**Core identity:** Local, deterministic, boring, trustworthy.

**Always add:**
- Safety mechanisms, verification, graceful degradation
- Read-only insights that help users understand their battery
- Automation that prevents user mistakes (overrides expiring, preconditions)

**Never add:**
- Cloud sync, accounts, or telemetry
- AI/ML optimization or predictions
- Cross-device features
- Social features or sharing
- Anything that requires a network connection to function
