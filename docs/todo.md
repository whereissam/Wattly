# Development Todo

## Step 0: Feasibility & Test Harness

> Prove we can read battery data reliably and understand the SMC on the target machine before writing any UI or privileged code.

* [x] **Create Swift Package project structure**
  * `/Sources/CSMCKit/` — pure C SMC IOKit interface
  * `/Sources/SMCKit/` — Swift overlay for CSMCKit
  * `/Sources/BatteryKit/` — battery reading abstraction
  * `/Sources/WattlyKit/` — core logic (hardware detection, control service, dry-run)
  * `/Sources/wattly/` — CLI prototype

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
  * Create launchd plist at `Contents/Library/LaunchDaemons/com.wattly.helper.plist`:
    ```xml
    <key>Label</key>
    <string>com.wattly.helper</string>
    <key>BundleProgram</key>
    <string>Contents/MacOS/WattlyHelper</string>
    <key>MachServices</key>
    <dict>
        <key>com.wattly.helper</key>
        <true/>
    </dict>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    ```
  * Register in app startup:
    ```swift
    let service = SMAppService.daemon(plistName: "com.wattly.helper.plist")
    try service.register()
    ```

* [x] **Implement XPC protocol**
  * Define shared protocol (used by both app and helper):
    ```swift
    @objc protocol WattlyHelperProtocol {
        func getStatus(reply: @escaping (Data?, Error?) -> Void)
        func setChargeLimit(percent: Int, reply: @escaping (Error?) -> Void)
        func setInhibitCharging(enabled: Bool, reply: @escaping (Error?) -> Void)
        func resetToDefault(reply: @escaping (Error?) -> Void)
    }
    ```

* [x] **Implement XPC listener in helper**
  ```swift
  let listener = NSXPCListener(machServiceName: "com.wattly.helper")
  // In delegate: verify peer code signature before accepting connection
  // Export WattlyHelperProtocol implementation
  ```

* [x] **Implement XPC client in app**
  ```swift
  let connection = NSXPCConnection(machServiceName: "com.wattly.helper", options: .privileged)
  connection.remoteObjectInterface = NSXPCInterface(with: WattlyHelperProtocol.self)
  ```

* [x] **Code signing setup**
  * Helper Info.plist: `SMAuthorizedClients` → `identifier "com.wattly.app" and anchor apple generic` (Resources/WattlyHelper-Info.plist)
  * App Info.plist: `SMPrivilegedExecutables` → `identifier "com.wattly.helper" and anchor apple generic` (build.sh generates)
  * Embed Info.plist into helper binary via `-sectcreate __TEXT __info_plist` linker flag in Package.swift
  * Sign helper separately from main app (build.sh `--sign` flag)

* [x] **Safety mechanisms in helper**
  * Watchdog timer: 30s heartbeat timeout → `resetToSafeState()` (Watchdog.swift)
  * Signal handlers: SIGTERM/SIGINT/SIGHUP → reset + exit (main.swift)
  * Refuses writes for unsupported hardware (HelperService.swift)
  * Rate limit: 5s minimum between SMC writes (HelperService.swift)
  * Audit log: ring buffer of last 1000 entries in `~/Library/Logs/Wattly/audit.log` (AuditLog.swift)
  * Resets to safe state on startup (in case previous run crashed mid-write)

* [x] **Harden hardware-side failsafe** *(strengthening)*
  * SIGKILL edge case covered: `resetToSafeState()` on startup handles unclean shutdown
  * SIGTERM handler calls `resetToSafeState()` as the very first action before any cleanup
  * `ShutdownTracker` records clean/unclean shutdown via marker file
  * `getHelperDiagnostics` XPC call exposes `lastShutdown` status in diagnostics export

* [x] **Helper lifecycle management**
  * `getVersion()` XPC call returns protocol version + hardware info
  * App can compare `kWattlyHelperProtocolVersion` to detect mismatch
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
  * `ChargeLimitController` in WattlyKit wires PowerSourceMonitor → HelperClient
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
  * `SleepWakeHandler` in WattlyKit listens for `willSleepNotification` / `didWakeNotification`
  * On sleep: controller pauses, stops periodic checks, no SMC writes
  * On wake: 2s delay for IOKit to settle, then re-evaluates charge limit
  * Handles Apple Silicon CH0C reset during sleep via re-evaluation

* [x] **Adaptive re-verify on wake** *(strengthening — replace fixed 2s delay)*
  * macOS often resets `CH0C` during the first few seconds after wake
  * New wake sequence: evaluate immediately, re-check at 5s, final verify at 7s
  * Replaces fixed 2s delay with multi-step adaptive re-verification

* [x] **Battery state model**
  * `BatteryStatus` in BatteryKit — hardware readings (percent, capacity, cycles, temp, voltage, amperage, charging, AC)
  * `ChargeControlState` in WattlyKit — controller state (limit, inhibiting, active)
  * Separation: BatteryStatus is pure hardware data, ChargeControlState is app-level control state

---

## Step 3: UI Development (SwiftUI)

> Build a minimal, native-feeling menu bar app.

* [x] **Menu bar app wrapper**
  * `@main` App with `MenuBarExtra` + `.menuBarExtraStyle(.window)` (WattlyApp.swift)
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
  * Ring buffer: last 1000 entries, stored in `~/Library/Logs/Wattly/`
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
  * Copies binaries (Wattly + WattlyHelper) and launchd plist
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
    * `SetChargeLimitIntent` — "Set Wattly charge limit to X%"
    * `GetBatteryStateIntent` — "Get battery status from Wattly" (returns level, health, temp)
    * `StartCalibrationIntent` — "Start Wattly battery calibration"
    * `ToggleChargingIntent` — "Pause/resume charging via Wattly"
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
    thermal pressure silently ignoring writes, competing battery apps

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

> What Wattly is — and what it must never become.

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

---

## Step 12: Discharge Control

> Allow the Mac to actively drain its battery to a target level even while plugged in, using the existing `CH0I` force-discharge SMC key.

* [x] **Add `setForceDischarge(enabled:)` XPC method**
  * Extend `WattlyHelperProtocol` with `func setForceDischarge(enabled: Bool, reply: @escaping (NSError?) -> Void)`
  * Bump `kWattlyHelperProtocolVersion` to 4
  * In `HelperService.swift`, write `CH0I` → `0x01` (enable) or `0x00` (disable)
  * Validation: Apple Silicon only (Intel lacks force-discharge support)
  * Rate-limited like other SMC writes (5s minimum)

* [x] **Implement automatic discharge in `ChargeLimitController`**
  * When the battery is above `limitPercent` and AC is connected, activate force-discharge via `setForceDischarge(enabled: true)`
  * Deactivate when battery reaches `limitPercent` (or `lowerLimit` if sailing mode is on)
  * Respect `hardFloor` — never discharge below this value
  * New `InhibitReason` case: `.activeDischarge`
  * New `ChargeControlState` case: `.discharging` for UI indication

* [x] **Add manual discharge UI**
  * "Discharge to Limit" button in popover (visible when battery > limit and AC connected)
  * Progress indication showing current % → target %
  * Cancel button to stop discharge immediately (resets `CH0I` to `0x00`)
  * Disabled when hardware doesn't support `CH0I` or helper not installed

* [x] **Safety: auto-stop discharge on AC disconnect**
  * If power source changes to battery during active discharge, immediately disable `CH0I`
  * Log: "Force discharge stopped: AC disconnected"

* [x] **Safety: always reset `CH0I` in `resetToDefault()`**
  * Already done (line 180 of `HelperService.swift` resets `CH0I` → `0x00`)
  * Verify watchdog timeout and signal handlers also clear `CH0I`

---

## Step 13: Hardware Battery Percentage

> Show the real SMC-reported battery percentage alongside the macOS-smoothed value, so power users can see the unfiltered truth.

* [x] **Add `getRawBatteryPercent()` XPC method**
  * Read `B0FC` (Full Charge Capacity) and `B0RM` (Remaining Capacity) SMC keys
  * Return `rawPercent = (B0RM / B0FC) × 100`
  * Alternatively, compute from `AppleRawCurrentCapacity / AppleRawMaxCapacity` already in `BatteryReader`

* [x] **Add raw percent to `BatteryStatus` model**
  * New field: `rawPercent: Int?` (nil when unavailable)
  * `BatteryReader.readStatus()` populates from `AppleRawCurrentCapacity / AppleRawMaxCapacity`

* [x] **Toggle in preferences: "Show hardware battery percentage"**
  * New `@AppStorage("showHardwarePercent")` in `AppViewModel`
  * When enabled, popover shows both percentages: "82% (HW: 83%)"
  * Menu bar can optionally show hardware % instead of macOS %

* [x] **Display in popover stats section**
  * Show macOS % vs hardware % side by side
  * Tooltip explaining the difference: "macOS smooths the battery percentage for consistency. Hardware % is the raw value from the battery controller."

---

## Step 14: Top-Up Charge

> Allow the battery to charge to 100% temporarily and auto-revert when unplugged, covering the "I need a full charge for my flight" use case without forgetting to re-enable the limit.

* [x] **Extend `ChargeOverride` with an "until unplug" mode**
  * New override type: `.untilUnplug` (in addition to existing timed overrides)
  * When AC disconnects, automatically revert to the user's normal charge limit
  * Persisted to disk so it survives app restart

* [x] **"Top Up" button in popover**
  * Visible when charge limit < 100% and AC is connected
  * One tap: sets limit to 100% with `.untilUnplug` override
  * Shows "Charging to 100% — will revert on unplug" status text
  * Cancel button to revert immediately

* [x] **Power source monitoring for auto-revert**
  * `PowerSourceMonitor` `.acDisconnected` event triggers override expiry
  * Small delay (5s) before reverting to handle brief AC fluctuations
  * Log: "Top-up override reverted: AC disconnected"

* [x] **App Intent: `TopUpIntent`**
  * "Charge to full until I unplug" shortcut
  * Returns confirmation with current battery % and estimated time to full

---

## Step 15: Sleep & Quit Charging Behavior

> Give users fine-grained control over what happens to charging when the Mac sleeps or the app exits.

* [x] **Stop charging when sleeping**
  * New `@AppStorage("inhibitChargingOnSleep")` toggle in preferences
  * When enabled, `SleepWakeHandler.onSleep` calls `setInhibitCharging(enabled: true)` preemptively
  * On wake, re-evaluate normally (existing wake re-verification at 0s/5s/7s handles this)
  * Prevents the common issue: Mac charges to 100% overnight while sleeping

* [x] **Persist charging state across app quit (Apple Silicon)**
  * Apple Silicon `CH0C` key persists after app exit — document this behavior
  * New `@AppStorage("persistOnQuit")` toggle (default: false)
  * When enabled, do NOT reset `CH0C` on quit — charging stays inhibited
  * When disabled (default), existing `autoResetOnQuit` behavior applies
  * Warning text: "Charging will remain paused even after quitting Wattly"

* [x] **Disable sleep until charge limit reached**
  * New `@AppStorage("preventSleepUntilLimit")` toggle
  * Uses `IOPMAssertionCreateWithName` with `kIOPMAssertionTypePreventUserIdleSystemSleep` (same pattern as `CalibrationController`)
  * Acquire assertion when charging toward limit, release when limit reached
  * Auto-release after 4 hours maximum (safety timeout)
  * Show active assertion in popover: "Preventing sleep until 80%"

* [x] **UI in preferences**
  * New "Sleep & Quit" section in General preferences tab
  * Three toggles with explanatory subtitles
  * Warn about energy impact of sleep prevention

---

## Step 16: MagSafe LED Control

> Control the MagSafe charging indicator LED color to reflect Wattly's charging state.

* [x] **Research MagSafe LED SMC keys**
  * Known candidates: `APTS`, `ALSC`, `ACLT` — need hardware testing
  * Implemented using `ACLC` key: 0x01=auto, 0x03=green, 0x04=orange
  * Documented in `HardwareDetector.swift` key mapping (`magSafeLEDKey`)

* [x] **Add `setMagSafeLED(color:)` XPC method (if feasible)**
  * Colors: `.green` (limit reached), `.orange` (charging), `.off` (discharged)
  * Map to SMC key value (likely a single byte)
  * Only available when MagSafe hardware detected

* [x] **Automatic LED behavior**
  * Green: charge limit reached, charging inhibited
  * Orange: actively charging toward limit
  * Default macOS behavior when Wattly control is disabled
  * Toggle in preferences: "Control MagSafe LED color"

* [x] **Graceful fallback**
  * If LED control key not found, silently disable the feature
  * Log: "MagSafe LED control unavailable: SMC key not found"
  * Hide toggle from preferences on unsupported hardware

---

## Step 17: Power Flow Visualization

> Show a real-time Sankey-style diagram of power flowing through the system — from AC adapter to system and battery.

* [x] **Build `PowerFlowModel`**
  * Data sources (all already available in `BatteryReader`):
    * AC adapter wattage: `Voltage × InstantAmperage` (when AC connected)
    * Battery charge/discharge rate: `Voltage × |InstantAmperage|` (when on battery)
    * System draw: inferred as `AC wattage - battery charge rate` (when charging)
  * Refresh rate: match `menuBarUpdateInterval` (default 30s)
  * Struct with `adapterWatts`, `systemWatts`, `batteryWatts`, `direction` (charging/discharging/idle)

* [x] **Build `PowerFlowView` (SwiftUI Canvas or Shape-based)**
  * Three nodes: AC Adapter → System → Battery
  * Animated flow lines with width proportional to wattage
  * Color coding: green (charging), orange (discharging), gray (idle)
  * Wattage labels on each flow path
  * Compact enough to fit in popover (≈200pt height)

* [x] **Integrate into popover**
  * New section below battery stats, collapsible via DisclosureGroup
  * Toggle in preferences: "Show power flow diagram"
  * `@AppStorage("showPowerFlow")` default false

* [x] **Historical power data (optional enhancement)**
  * `PowerHistory` (WattlyKit) logs hourly-averaged system draw to Application Support (`power-history.json`), retains 48h
  * Recorded from `PowerFlowData.systemWatts` on every power event in `AppViewModel.startMonitoring`
  * Mini 24h sparkline (area + line) in the Dashboard "Power Consumption" card with "Last 24h avg" readout
  * Useful for identifying power-hungry apps/behaviors

---

## Step 18: Charge Scheduling

> Let users define time-based rules for when charging should be active, covering "charge to 100% by 8am" and "never charge between 10pm and 6am" use cases.

* [x] **Build `ChargeSchedule` model**
  * Stored in Application Support JSON (not UserDefaults — too complex)
  * Schedule entry:
    ```swift
    struct ScheduleEntry: Codable {
        var id: UUID
        var name: String
        var enabled: Bool
        var days: Set<Weekday>          // Mon-Sun
        var startTime: DateComponents    // hour + minute
        var endTime: DateComponents      // hour + minute
        var targetPercent: Int           // charge to this level during window
        var outsidePercent: Int          // limit to this level outside window
    }
    ```
  * Multiple schedules supported (e.g., weekday vs. weekend)
  * Conflict resolution: most restrictive schedule wins

* [x] **Build `ScheduleController`**
  * Timer-based evaluation: checks every 60s which schedule is active
  * On schedule transition, updates `ChargeLimitController.limitPercent`
  * Integrates with existing control loop — schedule just changes the target
  * Persists active schedule ID so it survives app restart

* [x] **"Ready by" mode**
  * User sets "I need 100% by 8:00 AM"
  * Controller calculates: given current %, charging speed, and time remaining → starts charging at the latest possible moment
  * Uses historical charge rate data (from `PowerFlowModel`) for prediction
  * Keeps battery at normal limit until the calculated start time

* [x] **Schedule UI**
  * New "Schedule" tab in preferences
  * List of schedule entries with enable/disable toggles
  * Add/edit sheet with day picker, time pickers, and percent sliders
  * "Ready by" quick-add: just pick a time and target percent
  * Active schedule shown in popover: "Charging to 100% (scheduled until 8:00 AM)"

* [x] **App Intent: `SetScheduleIntent`**
  * "Set Wattly to charge to 100% by 8 AM tomorrow"
  * Creates a one-time schedule entry that auto-deletes after execution

---

## Step 19: Extended Shortcuts & Automation

> Expand the App Intents surface to cover every controllable feature, enabling full automation via Shortcuts, Siri, and Focus modes.

* [x] **New App Intents**
  * `SetSailingModeIntent` — Enable/disable sailing mode with optional spread parameter
  * `SetHeatProtectionIntent` — Enable/disable with optional threshold parameter
  * `GetPowerFlowIntent` — Returns current AC watts, system watts, battery watts
  * `SetDischargeIntent` — Start/stop active discharge to a target percent
  * `GetHealthReportIntent` — Returns health %, cycle count, capacity, temperature trend
  * `SetScheduleActiveIntent` — Enable/disable a named schedule
  * `TopUpIntent` — Charge to 100% until unplug (from Step 14)

* [x] **Shortcuts `AppShortcutsProvider` expansion**
  * Register all new intents with suggested phrases
  * Group into categories: "Charging", "Protection", "Information", "Automation"
  * Provide parameter summaries for Shortcuts UI

* [x] **Focus mode integration**
  * `AppIntentDonation` for automatic suggestions:
    * "Work" focus: suggest enabling charge limit
    * "Sleep" focus: suggest inhibiting charging overnight
    * "Travel" focus: suggest top-up to 100%
  * Users configure via Shortcuts automations tied to Focus activation

* [x] **Automator action (legacy support)**
  * CLI tool (`wattly`) already exists — add missing subcommands:
    * `wattly discharge --to 60`
    * `wattly schedule --enable "weekday"`
    * `wattly power-flow`
  * Enables scripting for users who prefer shell automation over Shortcuts

---

## Step 20: Multi-Session & Enterprise Considerations

> Ensure the helper correctly serves multiple user sessions and handle edge cases around fast user switching and managed environments.

* [x] **Fast user switching support**
  * Helper already runs as root daemon serving all sessions
  * Add per-session tracking: `connectionAuditSessionID` in XPC delegate
  * Last-writer-wins policy: most recently connected app session controls the limit
  * Log session switches: "Session switched: user A → user B, limit preserved at 80%"

* [x] **Multi-session conflict resolution UI**
  * If another session has a different limit, show warning in popover:
    "Another user session has set a different charge limit (70%)"
  * Option to "Take control" (override) or "Follow" (adopt other session's limit)

* [x] **MDM / managed preferences support**
  * Read from managed preferences domain (`com.wattly.managed`):
    * `maxChargeLimit` — IT-enforced ceiling
    * `minChargeLimit` — IT-enforced floor
    * `disableCalibration` — prevent calibration mode
    * `disableDischarge` — prevent force discharge
  * When managed, show lock icon on restricted controls: "Managed by your organization"
  * Log: "Managed policy applied: maxChargeLimit = 80"

* [x] **Helper protocol versioning for rolling upgrades**
  * When app sends an unknown XPC method to an older helper, helper returns `.versionMismatch`
  * App detects mismatch and prompts: "Please update the helper to use this feature"
  * Backward-compatible: new app works with old helper (new features just disabled)
  * Forward-compatible: old app works with new helper (extra methods ignored)

---

## Step 21: Install Wizard & Permission Onboarding

> Guide first-time users through a step-by-step setup flow that explains each permission, why it's needed, and how to enable it — so the app is fully functional before the user ever sees the popover.

* [x] **Build `SetupWizardView` (multi-step sheet)**
  * Full-window modal presented on first launch (gate via `@AppStorage("hasCompletedOnboarding")`)
  * Step indicator at top (dots or progress bar) showing current position
  * Each step has: illustration/SF Symbol, title, explanation text, action button, skip option
  * Navigation: Back / Next / Skip buttons, final "Done" dismisses wizard
  * Re-accessible from preferences: "Run Setup Wizard Again" button in General tab

* [x] **Step 1 — Welcome**
  * App icon + "Welcome to Wattly" title
  * Brief value proposition: "Extend your Mac's battery lifespan with smart charge control"
  * "Get Started" button to proceed
  * Hardware compatibility check shown inline:
    * Chip family detected (e.g., "Apple M4 — fully supported")
    * If unsupported: explain read-only mode and what features are available

* [x] **Step 2 — Install Privileged Helper**
  * Explain why root access is needed: "Wattly needs a small background helper to control charging via the SMC hardware interface"
  * What it does / doesn't do (bullet points):
    * "Runs as a lightweight background service"
    * "Only communicates with the Wattly app"
    * "Can be fully uninstalled from preferences"
    * "No data leaves your Mac"
  * "Install Helper" button → calls `SMAppService.daemon(...).register()`
  * Explain the macOS system prompt: "macOS will show a 'Background Items Added' notification — this is expected"
  * Show success/failure state inline after attempt
  * Skip option: "Skip — you can install later from Preferences → Advanced"

* [x] **Step 3 — Notification Permission**
  * Explain what notifications are used for:
    * "Charge limit reached"
    * "Heat protection activated"
    * "Calibration progress updates"
  * "Enable Notifications" button → `UNUserNotificationCenter.requestAuthorization(options: [.alert, .sound])`
  * Handle all outcomes:
    * Granted: checkmark + "Notifications enabled"
    * Denied: explain how to enable later in System Settings → Notifications → Wattly
    * Already granted: auto-advance or show checkmark
  * Skip option: "Skip — notifications are optional"

* [x] **Step 4 — Recommended Settings**
  * Present "Recommended Battery Care" mode as the default choice
  * Explain what it enables (charge limit 80%, sailing mode, heat protection)
  * Two options:
    * "Use Recommended Settings" (default, highlighted) — enables Recommended Mode
    * "I'll configure manually" — leaves all settings at defaults, user tunes in preferences
  * Brief preview of what the popover will look like with these settings

* [x] **Step 5 — All Set**
  * Summary checklist of what was configured:
    * Helper: Installed / Skipped
    * Notifications: Enabled / Skipped
    * Settings: Recommended / Manual
  * "Open Wattly" button dismisses wizard and shows the menu bar popover
  * Tip: "Click the battery icon in your menu bar to access Wattly anytime"

* [x] **Track setup state**
  * `@AppStorage("hasCompletedOnboarding")` — gates the wizard (default: false)
  * `@AppStorage("onboardingVersion")` — version number so future updates can re-show wizard for new steps
  * If user quits mid-wizard, resume at the last incomplete step on next launch
  * Persist step progress so partially completed setups aren't lost

* [x] **Handle edge cases**
  * App update with new onboarding steps: check `onboardingVersion < currentOnboardingVersion` → show only new steps
  * Helper already installed (e.g., reinstall scenario): auto-check step 2 and skip or show as complete
  * Running on unsupported hardware: skip helper install step, explain read-only mode clearly
  * MDM-managed environment: respect managed preferences, show lock icons on restricted steps

---

# Product Layer — Engine → Product Transition

> The engine is 9/10. The product is 5/10. These steps don't add features — they turn existing capabilities into something users trust, understand, and love. Priority order matters.

---

## Step 22: Reason Engine — "Why Is This Happening" (P0)

> The #1 support killer. Users don't distrust bugs — they distrust silence. Every charging state change must have a human-readable explanation.

* [x] **Build `ReasonEngine` model**
  * Every `ChargeControlState` transition produces a `[ChargeReason]` array
  * Reason types:
    ```swift
    enum ChargeReason {
        case userLimitReached(limit: Int)
        case sailingRangeReached(upper: Int, lower: Int)
        case heatProtectionTriggered(temp: Double, threshold: Double)
        case macOSOverrideDetected
        case scheduleActive(name: String)
        case topUpActive(expiresAt: Date?)
        case calibrationPhase(phase: CalibrationPhase)
        case overrideExpired
        case manualPause
    }
    ```
  * Each reason has a `localizedDescription` and optional `suggestion` string
  * Persisted in memory (last 50 reasons) for timeline display

* [x] **Display in popover — always visible**
  * Below the battery percentage, show current state + reason:
    ```
    Charging paused at 80%
    • User limit reached
    • Battery temperature: 33°C (normal)
    • macOS override: not detected
    ```
  * When macOS overrides:
    ```
    ⚠️ Charging resumed unexpectedly
    • macOS optimized charging override detected
    [Open Battery Settings]
    ```
  * Compact mode: single-line reason, expandable to full detail

* [x] **Reason-annotated notifications**
  * All existing notifications gain a reason suffix:
    * "Charging paused — limit reached (80%)" instead of just "Charging paused"
    * "Charging resumed — macOS override detected" instead of "Charging resumed"
  * Reduces support load by 50%+

---

## Step 23: Trust Indicator UI (P0)

> Replace `ControlConfidence` engineering model with a user-facing trust badge. One glance = "is this working?"

* [x] **Status badge in popover header**
  * Three states, always visible next to battery %:
    * 🟢 **Fully Controlled** — "Wattly is managing your charging"
    * 🟡 **Partially Controlled** — "macOS may be overriding charge control"
    * ⚪ **Read-only** — "Monitoring only — helper not installed"
  * Badge is tappable → expands to show `ReasonEngine` detail
  * Maps directly from existing `ControlConfidence` enum

* [x] **Menu bar icon tint reflects trust state**
  * Full: default icon color
  * Degraded: yellow tint or warning dot overlay
  * Read-only: gray/dim icon
  * Users can see trust state without opening popover

* [x] **macOS override detection → proactive guidance**
  * When confidence downgrades to `.degraded`, show actionable alert:
    ```
    ⚠️ macOS is overriding charge control

    Possible causes:
    • Optimized Battery Charging is enabled
    • Thermal pressure from system load
    • Another battery app is running

    [Open Battery Settings]  [Dismiss]
    ```
  * One-time per override episode (not spammy)
  * "Open Battery Settings" deep-links to `x-apple.systempreferences:com.apple.Battery-Settings.extension`

---

## Step 24: Activity Timeline (P0)

> Productize the existing audit log into a user-facing timeline. Proves the app is working and builds trust over time.

* [x] **Build `TimelineEvent` model**
  * Derived from existing `AuditLog` entries, simplified for user consumption
  * Event types:
    * Charging started / paused / resumed
    * Limit reached
    * Heat protection triggered / released
    * macOS override detected / cleared
    * Schedule activated / deactivated
    * Top-up started / auto-reverted
    * Calibration phase transitions
  * Each event: timestamp, icon (SF Symbol), title, subtitle (reason), color

* [x] **Build `TimelineView`**
  * Grouped by day with relative headers ("Today", "Yesterday", date)
  * Scrollable list in a new "Activity" section (popover or preferences tab)
  * Each entry: `[icon] [time] [title]` — e.g., `⏸ 08:45 Charging paused at 80%`
  * Compact: last 5 events visible in popover, full list in preferences
  * Filter by event type (optional)

* [x] **Persist timeline to disk**
  * Store in Application Support (separate from raw audit log)
  * Keep last 30 days of user-facing events
  * Lightweight JSON, rotated weekly

---

## Step 25: Mode-Based UX — Simple Modes (P1)

> Replace the 20+ scattered settings with 3 clear modes. Power users still get advanced settings behind a disclosure.

* [x] **Define 3 user-facing modes**
  * **🛡 Protect (default)**
    * Charge limit: 80%
    * Sailing mode: on (5% spread)
    * Heat protection: on (35°C)
    * Discharge to limit: on
    * "Maximum battery lifespan"
  * **✈️ Travel**
    * Allow charge to 100%
    * Auto-revert when unplugged (uses existing top-up logic)
    * "Full charge for when you need it"
  * **⚡ Full Power**
    * No charge limit
    * No inhibition
    * "Unrestricted charging"

* [x] **Build `ModeController`**
  * `currentMode` published for UI
  * Mode switch applies all underlying settings atomically
  * "Custom" mode auto-activates when user manually changes any setting
  * Mode persisted in `@AppStorage`

* [x] **Mode-based popover UI**
  * Mode selector at top of popover (segmented control or pill buttons)
  * Switching mode shows brief confirmation of what changed
  * Advanced settings still accessible via "Customize..." link → expands full settings
  * Replaces "Recommended Mode" toggle from Step 10 (superset)

* [x] **Mode-aware App Intents**
  * `SetModeIntent` — "Set Wattly to Travel mode"
  * `GetModeIntent` — "What mode is Wattly in?"
  * Focus mode suggestions updated to use modes instead of individual settings

---

## Step 26: macOS Override Detection & User Guidance (P1)

> Turn the existing confidence downgrade into active debugging assistance. When something goes wrong, help the user fix it.

* [x] **Detect specific override causes**
  * Check `com.apple.smartcharging` preference for Optimized Charging state
  * Check running processes for competing apps (`AlDente`, `BatFi`, `Battery Toolkit`)
  * Check `thermalState` for thermal throttling
  * Check `powerd` assertions via `pmset -g assertions`
  * Map each to a specific `OverrideCause` enum

* [x] **Build `OverrideGuideView`**
  * Shown when `ControlConfidence` is `.degraded`
  * Lists detected causes with fix instructions:
    * Optimized Charging → "Turn off in System Settings → Battery → Battery Health"
    * Competing app → "Quit [app name] — only one app should control charging"
    * Thermal → "Your Mac is hot — charging will resume when temperature drops"
  * Direct links to relevant System Settings panes
  * "Check Again" button to re-run detection

* [x] **Override history tracking**
  * Log override episodes: start time, duration, detected cause, resolution
  * Show in Timeline: "macOS overrode charging for 2h (Optimized Charging)"
  * Helps users understand patterns (e.g., overrides always happen at night)

---

## Step 27: Battery Stress Score & Insights (P2)

> Turn raw telemetry (temp, time above 90%, cycles, charge speed) into a single actionable number. This is insight, not raw data.

* [x] **Build `StressScoreEngine`**
  * Daily stress score: 0–100 (lower = better)
  * Inputs (weighted):
    * Hours above 90% charge (weight: 30%)
    * Average temperature while charging (weight: 25%)
    * Number of charge cycles today (weight: 20%)
    * Time at high charge rate (>50W) (weight: 15%)
    * Time at extreme temp (>40°C) (weight: 10%)
  * Score buckets: Low (0–30), Medium (31–60), High (61–100)
  * Historical daily scores persisted in Application Support

* [x] **Stress score display**
  * In popover insights section:
    ```
    Today's Battery Stress: Low
    • 0h above 90%  •  Avg 32°C  •  0.3 cycles
    ```
  * Weekly summary in Insights preferences tab
  * Trend sparkline (last 7/30 days)
  * Color-coded: green (low), yellow (medium), red (high)

* [x] **Stress-based smart suggestions**
  * If stress is consistently High: "Consider lowering your charge limit"
  * If temperature is the main contributor: "Your Mac runs hot while charging — try improving airflow"
  * Max 1 suggestion per day, dismissable

---

## Step 28: Use-Case Shortcuts (P2)

> Replace "build your own schedule" with one-tap common use cases. 80% of users need 3 actions, not a schedule builder.

* [x] **Quick actions in popover**
  * Always visible below the mode selector:
    * **"Charge to full by tomorrow morning"**
      * One tap: creates a ready-by schedule for next day 8 AM (or user's configured wake time)
      * Uses existing `ScheduleController` ready-by logic
      * Auto-deletes after execution
    * **"Pause charging tonight"**
      * One tap: inhibits charging until next morning (6 AM default)
      * Uses existing `ChargeOverride` with timed expiry
    * **"Charge to full now"**
      * One tap: top-up to 100% with auto-revert on unplug (existing top-up flow)
  * Context-aware visibility: only show relevant actions (e.g., don't show "charge to full" when already at 100%)

* [x] **App Intents for natural language**
  * "Charge my Mac for my flight tomorrow"
  * "Don't charge tonight"
  * "Full battery by 8 AM"
  * Map to the same quick actions, enabling Siri and Shortcuts automation

---

## Step 29: Education Layer — macOS Comparison (P2)

> Build trust by explaining what Wattly does differently from macOS Optimized Charging. This is a trust builder, not a feature.

* [x] **"How is this different?" section in onboarding (Step 4 addition)**
  * Side-by-side comparison:
    ```
    macOS Optimized Charging:
    • Learns from your usage patterns
    • Unpredictable timing
    • No user control over target %
    • May charge to 100% before you expect

    Wattly:
    • Deterministic — does exactly what you set
    • Immediate effect
    • You choose the limit
    • Full visibility into what's happening
    ```
  * Brief, non-aggressive, factual

* [x] **"Learn More" link in preferences**
  * Expandable section in General preferences explaining:
    * Why 80% is the recommended limit (lithium-ion chemistry)
    * What sailing mode does and why it reduces wear
    * Why heat matters for battery longevity
    * How SMC control works (simplified, non-technical)
  * Links to Apple's own battery health documentation

* [x] **First-week tips (drip notifications)**
  * Day 1: "Wattly is protecting your battery at 80%"
  * Day 3: "Your battery spent 0 hours above 90% this week — great!"
  * Day 7: "Battery stress this week: Low. Check your Activity timeline for details."
  * Opt-in during onboarding, auto-disabled after week 1
  * Builds confidence that the app is actively working

---

# Thermal Layer — SMC Control Beyond Charging

> Capabilities ported from [smctl](https://github.com/leaperone/smctl) (MIT, with attribution), adapted to Wattly's CSMCKit→SMCKit→BatteryKit→WattlyKit layering. Extends Wattly from charge-only to full SMC fan + thermal control. See `docs/superpowers/specs/2026-06-21-fan-control-design.md`.

---

## Step 30: Hardened SMC Layer & Fan Control

> Add Apple Silicon fan control on top of a hardened SMC foundation, driven by an always-on thermal-safety loop in the privileged helper.

* [x] **Harden the SMC layer**
  * `SMCDataDecoder` + `FourCharCode`: typed decode of `flt`/`fpe2`/`sp78`/`ui*`/`si*` with platform byte order
  * `SMCWriteBackend` protocol with flt-tolerant verified read-back writes; `SMCClient` adapter
  * `SMCError` extended (`notFound`, `badCommand`, `keySizeMismatch`, `malformedData`, `writeVerificationFailed`)

* [x] **Fan I/O + capability detection (BatteryKit)**
  * `FanController`: manual RPM, direct→Ftst unlock fallback, restore-auto, Ftst gating
  * `FanCapabilityDetector`: probes fans + temperature sensors; reports fanless Macs (`hasControllableFans`)

* [x] **Helper fan loop (XPC v7)**
  * `kWattlyHelperProtocolVersion` bumped to 7; added `getFanInfo` / `setFanPolicy`
  * `FanLoopController`: 1 s loop → thermal safety guard → apply auto/manual/curve
  * Always-on `FanSafetyGuard` (100 °C base, 110 °C for `Tp*` hot-spots, debounce + latch, blind = unsafe; cannot be disabled)
  * Startup reconciliation + fan restore on shutdown/crash via `Watchdog.resetToSafeState` (never leave a brick)

* [x] **Fan control UI**
  * `FanControlView` with Auto / Manual / Curve modes, manual RPM slider, interactive temp→RPM curve editor + Quiet/Full presets, live readout
  * Graceful "no controllable fans" state on MacBook Air

* [x] **Pure-logic unit tests** (curve engine interpolation/hysteresis/slew, safety guard trip/latch/blind, startup reconciler, fan controller via mock backend, decoder)

* [ ] **Verify fan writes on hardware** *(pending — needs a MacBook Pro with the v7 helper installed; `wattly fans manual <rpm>` is the quickest check)*

---

## Step 31: Power & Thermal Telemetry

> A live, read-only view of how hard the machine is working and whether it's being throttled. Entirely unprivileged — no helper required.

* [x] **Telemetry reader (BatteryKit)**
  * `PowerReader` composes thermal pressure (`ProcessInfo`), CPU throttling (`pmset -g therm` via pure `PmsetThermParser`), and SMC power rails (`PSTR`/`PDTR`/`VD0R`/`ID0R`)
  * `ThermalPressure`, `CPUThrottleStatus`, `PowerSnapshot` models

* [x] **Power & Thermal tab**
  * `PowerTelemetryView` with self-contained polling view model (own SMC connection, pmset off the main actor): thermal pressure card, CPU speed card, power-rails card

* [x] **Unit tests** (pmset parser fixtures + reader with stub backend)

---

## Step 32: Configurable Alerts Engine

> Declarative rules that fire macOS notifications when the machine gets hot or starts throttling. App-side, no helper.

* [x] **Alert engine (WattlyKit)**
  * `AlertEngine`: edge-triggered state machine (debounce → fire → cooldown → resolve), ported from smctl
  * Metrics: thermal pressure, CPU throttle, battery temperature; `AlertRule`, `AlertEvent`, `AlertConditionInput`
  * `AlertRulesStore`: JSON persistence + sensible default rules

* [x] **App-side runner + UI**
  * `AlertsController`: 5 s evaluation from `PowerReader` + `BatteryReader`, posts via `NotificationManager`, started at launch
  * `AlertsView`: per-metric rule editor (threshold, cooldown, resolve), live readings, recent-events list

* [x] **Unit tests** (debounce, cooldown, resolve, per-metric conditions, disabled/missing-data)

---

## Step 33: CLI & Documentation

* [x] **`wattly` commands**
  * `power` — thermal pressure, CPU throttle, power rails (helper-free)
  * `fans` — status + temperatures (helper-free); `fans auto | manual <rpm> | curve quiet|full` via the v7 helper

* [x] **Documentation**
  * `docs/usage.md`: Fan Control, Power & Thermal, Alerts, and CLI reference sections
  * `README.md`: feature sections + updated Safety/Security notes
  * `smctl/` reference checkout gitignored (never tracked)

---

## Product Priority Summary

| Priority | Step | Impact | Effort |
|----------|------|--------|--------|
| **P0** | 22. Reason Engine | Kills 50% of support questions | Medium |
| **P0** | 23. Trust Indicator UI | Instant "is it working?" answer | Low |
| **P0** | 24. Activity Timeline | Trust through transparency | Medium |
| **P1** | 25. Mode-Based UX | Accessible to non-power-users | Medium |
| **P1** | 26. Override Detection & Guide | Active debugging for users | Medium |
| **P2** | 27. Battery Stress Score | Insight, not raw data | Medium |
| **P2** | 28. Use-Case Shortcuts | 80% use case in 1 tap | Low |
| **P2** | 29. Education Layer | Trust building for new users | Low |

---

## Future Feature Ideas

> Ideas for future development. Not prioritized yet.

### Battery Intelligence
* [x] **Smart charge predictions** — done as the learned top-up (Step 40, `feat/learned-topup-hotkeys`)
* [ ] **Battery aging forecast** — project health % over next 6/12 months based on current usage patterns
* [x] **Weekly/monthly battery health report** — `HealthReport` engine composes a digest (health delta, cycles added, avg stress, charge sessions over the period) and posts a notification at most once per chosen interval. Opt-in toggle + Weekly/Monthly picker in Notifications settings; gated by the global notifications toggle; evaluated at launch and on power events.
* [x] **Charge session analytics** — `ChargeSessionTracker` (pure, unit-tested state machine) detects contiguous charge sessions from battery samples; `ChargeSessionLog` persists them (`charge-sessions.json`). "Recent Charge Sessions" card in the Insights tab shows duration, start→end %, avg watts, and temp range per session. Also included in battery-data export (CSV + JSON).

### Automation & Integration
* [ ] **Shortcuts app actions** — expose more battery actions to Shortcuts (get health, get stress score, toggle sailing)
* [ ] **Focus mode integration** — auto-switch charge profiles based on active Focus mode (e.g., "Sleep" Focus = lower limit)
* [ ] **Calendar-aware charging** — detect early morning calendar events and auto-charge overnight
* [x] **Export battery data** — `BatteryDataExporter` (WattlyKit, pure/testable) exports battery history, hourly power draw, daily stress scores, and timeline events as combined JSON or multi-section CSV. "Export Battery Data…" button in Diagnostics tab; format chosen via the save panel's file extension (.csv/.json). Unit-tested (CSV sections/escaping, JSON structure, format dispatch).

### UI & Experience
* [x] **Interactive widget** — Charge Controls widget with Top Up / Discharge buttons (Step 40, `feat/learned-topup-hotkeys`)
* [x] **Menu bar chart** — `MenuBarSparkline` (Canvas line chart) in the menu bar showing the recent battery-level trend, auto-scaled to the observed min/max with a dot on the latest sample. Fed by an in-memory ring buffer (`recentBatteryLevels`, last 40 samples) in `AppViewModel`. Opt-in via "Battery Trend Sparkline" toggle in Menu Bar settings.
* [x] **Charge completion notification** — "Charged to 80% and holding" fires once per charge session via `NotificationManager.postChargeCompletion`, gated by `AppViewModel.notifyChargeCompletionIfNeeded` (only on the first transition into the holding state; sailing float cycles and heat blips don't re-fire; re-armed on AC disconnect)
* [ ] **Dark/light theme refinement** — ensure all views look great in both appearances
* [x] **Keyboard shortcuts** — ⌃⌥⌘B / L / T (Step 40, `feat/learned-topup-hotkeys`)
* [x] **Localization** — Traditional Chinese shipped (Step 38, `feat/zh-hant`, `Localizable.xcstrings`); Japanese and others not planned yet

### Advanced Features
* [ ] **Multi-Mac dashboard** — view battery stats from multiple Macs via iCloud sync
* [x] **Battery benchmark mode** — `BenchmarkEngine` (pure, unit-tested state machine) observes a continuous on-battery discharge and projects full-charge runtime; aborts if the charger is connected or the Mac sleeps so every run stays comparable. `BenchmarkController` drives it (own PowerSourceMonitor + 30s timer, `IOPMAssertion` to keep the system awake — purely observational, no SMC writes). `BenchmarkLog` persists the last 50 results (`benchmark-results.json`). New "Benchmark" sidebar tab (`BenchmarkView`) with start/stop, live progress, methodology, and a past-runs list with run-over-run trend arrows.
* [ ] **Power consumption breakdown** — show which system components are drawing the most power
* [ ] **Charge speed optimization** — suggest optimal charging wattage based on temperature and battery age

---

# USB-C Cable Layer — "What can this cable do?"

> A WhatCable-style ([whatcable](https://github.com/darrylmorley/whatcable), MIT) feature: a **Connections** tab that tells you, in plain English, what each USB-C cable/charger/device plugged into your Mac can actually do. Fully **unprivileged** (IORegistry + `system_profiler`) — no helper, no entitlements. New `USBKit` target (peer to `BatteryKit`). Spec: `docs/superpowers/specs/2026-07-17-usbc-cable-capabilities-design.md`. Plan: `docs/superpowers/plans/2026-07-17-usbc-cable-capabilities.md`.

## Step 34: USB-C Cable Capabilities — Phase 1 (WhatCable free tier)

> Everything a normal user sees in WhatCable. Verified feasible on Apple Silicon: cable e-marker VID/PID + VDO, device identity, PD profiles, and the USB device tree are all readable unprivileged.

**Data layer (`USBKit`)**

* [x] **Base `USBKit` target + core models** — `USBPortStatus`, `CableCapability`, `PowerProfile`, `DataSpeed`, `ConnectedDevice`; Sendable; wired into `Package.swift` (commit `19bfaa4`)
* [x] **Plain-English capability summarizer (baseline)** — `CapabilitySummarizer` (commit `cf464f3`); to be extended for headline + diagnostic lines
* [x] **Cable VDO decoder** — decode the e-marker Passive/Active Cable VDO bitfield → data speed, current (3A/5A), max voltage, PD watt ceiling (48V cap), passive/active. Validated against `Tests/USBKitTests/Fixtures/cable-vdo-oracle.json` (~23 real cables from the WhatCable database)
* [x] **Vendor-ID → name lookup** — bundle the USB-IF `usb.ids` vendor list; `VendorDatabase.name(forVID:)`; "Unregistered" when absent
* [x] **Cable/device identity parser** — `IOPortTransportComponentCCUSBPDSOP` (device) + `…SOPp` (cable e-marker) → VID, PID, product-type, raw VDOs
* [x] **Trust-signal engine** — flag unregistered VID, zeroed VID/PID, out-of-spec speed/power (informational, not alarming)
* [x] **HPM + PowerSource registry parsers** — `AppleHPMInterface` (transports, e-marker, orientation) + `IOPortFeaturePowerSource` (PD profiles) keyed by built-in port
* [x] **USB device tree parser** — `system_profiler -json SPUSBDataType` → nested devices (name, manufacturer, speed) under each port
* [x] **Charging-diagnostics engine** — determine the bottleneck (cable / charger / Mac) using PD profiles + Wattly's existing adapter watts; "Charging well at 96W" / "Cable is limiting charging speed" / "Charging at 30W (charger can do 96W)"
* [x] **Headline generator** — one-line port verdict ("USB-C with video · 90W charger", "Thunderbolt / USB4", "Nothing connected", "Slow USB device or charge-only cable")
* [x] **`IORegistryReader` + `USBConnectionScanner`** — real IOKit reader; correlate HPM + PowerSource + identity + device tree → rich `USBPortStatus`; derive `DataSpeed`
* [x] **CLI feasibility command** — `wattly connections` exercises the real readers on hardware (the reader glue can't be unit-tested)

**App / UI**

* [x] **`AppViewModel` integration** — publish `[USBPortStatus]`; scan off the main actor, throttled; refresh on wake
* [x] **Connections tab UI** — one card per port: headline, capability lines, diagnostic cards, charger power levels, connected-device tree, cable trust banner; "Show technical details" toggle; graceful "not available on this Mac" (Intel/older)
* [ ] **Onboarding** — extend the existing `SetupWizardView` with the menu-bar-vs-dock choice (don't duplicate the wizard)

## Step 35+: USB-C Cable — deferred Pro phases (backlog)

> Not in Phase 1. Each is its own later phase.

* [ ] **Live per-port power metering** — real-time watts/amps/volts per port, ~2s refresh
* [ ] **Cable history & fingerprinting** — recognise a cable by e-marker fingerprint; per-cable timeline, verdict, saved-cables list
* [ ] **PD contract inspector / event trace** — decoded active PD contract; negotiation timeline
* [ ] **Cable resistance estimation** — milliohm estimate from power samples
* [ ] **Port-health counters / liquid detection / CC advertisement** — lifetime plug counts, moisture sensor, advertised current level
* [ ] **Negotiation & Display diagnostics windows** — per-part support vs negotiated, weak-link highlight; monitor mode vs DP link
* [ ] **TUI dashboard + `--monitor` CLI** — full-screen terminal view; streaming/JSON output
* [ ] **Widget power sparkline** — desktop widget power chart
* [ ] **Community cable-model database & "Add this cable"** — brand/model match beyond vendor name; report-a-cable flow

## Step 36: Open-source release prep

> Make the repo safe and buildable for the public. Hardware identifiers (Mac serial/UUID in an old ioreg fixture, monitor serial, Thunderbolt domain UUIDs) were already scrubbed from all history and force-pushed on 2026-12-29.

* [x] **LICENSE** — MIT, `LICENSE` (2026-12-29, `chore/open-source-prep`)
* [x] **Third-party notices** — `THIRD_PARTY_NOTICES.md`; source headers now point there instead of the untracked `smctl/LICENSE` (2026-12-29, `chore/open-source-prep`). Covers smctl (MIT), WhatCable cable database (MIT), linux-usb.org `usb.ids` subset (GPL-2.0-or-later / BSD-3-Clause)
* [x] **Untrack private files** (2026-12-29, `chore/open-source-prep`) — `pitch-deck.html`, `.claude/` (kept locally, gitignored)
* [x] **Fresh clone builds** — verified: fresh clone + `make test` passes (2026-12-29, `chore/open-source-prep`) — `scripts/build.sh` and a `Makefile` build the Rust SMC static library first; README Quick Start updated
* [x] **`build.sh --sign` works without a provisioning profile** (2026-12-30, `chore/open-source-prep`) — xcodebuild builds unsigned and `codesign` signs widget, helper and app (no `--deep`, which could overwrite the nested identifiers); any Apple-issued certificate works, README explains how to pick one
* [x] **CI** — `.github/workflows/ci.yml`, GitHub Actions: cargo build, `swift build`, `swift test` on macOS

## Step 37: Display polish & correctness pass (2026-12-29, `feat/display-polish`)

* [x] **Xcode app build fixed** — `project.yml` was missing the `USBKit` target since the Connections tab landed, so `scripts/build.sh` failed; usb.ids now bundled into the app
* [x] **Setup wizard fits the window** — sheet was 620pt tall in a 600pt window, pushing Back/Next off-screen; choice cards are real buttons (VoiceOver/keyboard) with equal heights
* [x] **Chip name** — shows "Apple M4 Pro" not "Apple M4"; unknown future Apple chips no longer fall back to M1 (full support) but to the cautious M4 path (`HardwareDetectorTests`)
* [x] **Honest power numbers** — the adapter's *rating* was shown/recorded as the Mac's draw; `PowerFlowData.systemWattsKnown` + optional SMC measurement; history, widgets, Shortcuts and the dashboard show "not measured" instead (`PowerFlowModelTests`)
* [x] **Power Flow redesign** — node diagram (Adapter / Battery / Mac) with animated flow, full-width, scales with text size, respects Reduce Motion
* [x] **Calmer visual system** — neutral cards and page background (no tinted glows/blobs), neutral icons, accent color only on controls, color only for warnings; removed decorative dots and trend sparklines
* [x] **Dashboard** — two-column grid at the default window size, aligned stat tiles, no duplicate Battery Level card; "Time Remaining" no longer says "Fully charged" at 95%
* [x] **Controls** — native menu picker; steppers for numeric ranges; segmented control for 2–4 choices; section header icons larger than row icons, no icon tiles; remaining fixed-size text follows the Text Size setting
* [x] **Helper install errors** — plain-language messages (e.g. unsigned build) instead of "CFErrorDomainLaunchd error 4" (`HelperInstallErrorTests`)
* [x] **Charge Status said "Discharging to 80%" with no helper installed** — `ChargeLimitController` set inhibit/discharge state before the helper write and ignored its failure; and `HelperClient` calls to a missing helper never returned (XPC error handler dropped the error). State is now set only after the helper confirms; helper calls fail promptly (`ChargeLimitControllerTests`)
* [x] **App icon redesign** — new vector icon (battery holding at a dotted 80% limit line); `logo.svg`, `logo.png`, `Sources/Wattly/Resources/AppIcon.icns` (all sizes 16–1024 rendered from the SVG)
* [x] **Helper connects right after install** (2026-12-30, `feat/display-polish`) — the app gave launchd 5 × 0.5 s to start the newly blessed helper, then gave up until the next launch; it now backs off for about 35 s (`AppViewModel.startChargeControlWhenReady`)
* [x] **Helper install sheets: icon column aligned** (2026-12-30, `feat/display-polish`) — SF Symbols differ in width, so the first row's text started further right; icons get a fixed 22 pt frame, and the setup wizard's orange/blue/red icons are now neutral (`GeneralSettingsView`, `SetupWizardView`)
* [x] **Alerts page redesigned** (2026-12-30, `feat/display-polish`) — was stock segmented control, tick-mark sliders, checkboxes and system switches; now built like the Safety page: pill-switch header, reading tiles (colour only when a reading is abnormal), one grouped card per rule with icon, name, one-line summary and pill switch, then label-left/control-right rows using `PillSegmentedPicker` and `ValueStepper` (`AlertsView`)
* [x] **Brand look: graphite + battery green** (2026-12-30, `feat/display-polish`) — controls were stock blue on grey; now one accent taken from the app icon: `AccentColor` asset (switches, checkboxes, sliders, sidebar selection), `Brand` tokens in `DesignTokens.swift`, graphite gradient cards with a lit top edge on a graphite canvas, green gradient pill switches, green-outlined pill picker (Fans mode now uses it), Dashboard battery bar in the icon's green with its dotted line at the charge limit; 42 hard-coded blues replaced
* [x] **Menu bar icons designed for Wattly** (2026-12-30, `feat/display-polish`) — replaced the stock SF Symbol styles (leaf, plain circle, bolt-only: none showed level or limit) with five drawn template icons that each answer the same three things — level, charge limit, charging/heat — in different shapes: Wattly (the app icon's upright cell, default), Battery, Ring, Bar, Number (`MenuBarGlyph` in `MenuBarIcon.swift`). Old settings map to the closest new style; the picker previews each live and says what it shows
* [x] **No stock styles left on other pages** (2026-12-30, `feat/display-polish`) — primary actions (Start Calibration/Benchmark, Add schedule, Install Helper, wizard Next, Apply curve) use a green `capsuleProminent` button, secondary capsules are graphite; the new-schedule sheet drops the grouped Form for a `GroupedCard` with weekday chips in the user's language (was S M T W T F S), a 15-minute `TimeStepper` and `ValueStepper`s; Safety's discharge floor is a stepper; Fans uses `StyledSlider` and capsule buttons; Insights axis labels no longer truncate; remaining grey `.quaternary` fills replaced
* [x] **Overview and Charge Control cleanup** (2026-12-30, `feat/display-polish`) — `ValueStepper` draws its own − value + capsule instead of the native stepper (fixes it on every page); Charge Control's Automatic Discharge and Sailing Mode are one full-width card (were two cramped half cards with cut-off subtitles); sailing status no longer repeated three times; Overview drops the duplicate On-battery pill and the red 30-day health delta, power flow and power chart use brand green/neutral instead of orange, health bar uses the brand gradient, "Last 24h avg" and "wear" localizable
* [x] **Menu bar popover redesign** (2026-12-30, `feat/display-polish`) — calmer layout: header (%, one status line, health ring), a limit card (slider + status + Discharge), a mode card (`PillSegmentedPicker` + one-tap actions as capsules, each only when it applies), footer with Open / Details / Quit; graphite background instead of wallpaper-tinted vibrancy; removed the six identical grey buttons, the source/trust pills, the truncating Limit/Top Up chips, and the red 30-day delta
* [x] **More menu bar icons, on theme** (2026-12-30, `feat/display-polish`) — six drawn template icons built on the app icon's battery + dotted limit line: Wattly (upright cell), Limit Battery, Ring, Bar, Number, Segments; they show the real level, mark the charge limit and a bolt while charging (`MenuBarGlyph` in `MenuBarIcon.swift`). The picker previews each icon live at the current charge and limit
* [x] **Alerts page aligned** (2026-12-30, `feat/display-polish`) — header switch sits beside its text instead of after a wrapped line; rule cards put the switch on the right like every settings row; "Fire at" / "Fire below" labels share one fixed-width column so the segmented control and sliders start at the same x; rule card text uses one size (`AlertsView`)

## Step 38: Traditional Chinese (zh-TW) localization (2026-12-29, `feat/zh-hant`)

* [x] **String Catalog** — `Sources/Wattly/Resources/Localizable.xcstrings` with 694 zh-Hant strings (Taiwan wording); `defaultLocalization: en` in Package.swift, `developmentLanguage: en` in project.yml
* [x] **Shared components localize their text** — `Text(localized:)` for titles passed as `String` (cards, rows, sidebar, pickers, Power Flow); interpolated strings use `String(localized:)`
* [x] **Charge status and reasons translated** (2026-12-30, `feat/zh-hant`) — `ChargeControlState.statusDescription` (e.g. "Sailing mode (75–80%)") and every `ChargeReason` description/suggestion now go through `String(localized:)`; the helper suggestion pointed at a Settings → Advanced page that doesn't exist and now says General → Install Helper
* [ ] **Not yet localized** — notification bodies, App Intents/Shortcuts phrases, the widget, the `wattly` CLI, and the Connections tab's USB-C technical terms; check the remaining screens in zh-Hant on a real run
## Step 39: Charge limit not enforced (SMC)

* [x] **SMC calls all failed** (2026-12-30, `fix/smc-struct-layout`) — `SMCParamStruct` was declared packed in `rust/smc/src/lib.rs` and `smc.h` (74 bytes); AppleSMC expects the naturally aligned 80-byte struct, so every read and write was rejected. The charge limit was never enforced (battery charged to 94% with an 80% limit) and SMC power readings showed "—". Structs are now `repr(C)`, with size/offset tests and a C `_Static_assert`
* [x] **Newer SMC charging keys** (2026-12-30, `fix/smc-struct-layout`) — Mac16,8 firmware has no `CH0B`/`CH0C`/`CH0I`; it uses `CHTE` (inhibit) and `CHIE` (force discharge, on = 0x08). `HardwareDetector` probes the SMC and picks the key set; helper protocol bumped to 8 so the app asks for a helper reinstall
* [x] **Discharge and resume writes were rate-limited** (2026-12-30, `fix/smc-struct-layout`) — the helper accepts one SMC write per 5 s, and the controller sent inhibit + discharge (and stop-discharge + resume) back to back, so the second write always failed silently: Automatic Discharge never started. Every charge-control write now retries once the window passes (`ChargeLimitController.retryingRateLimit`, tested)
* [x] **Popover, second pass: flat** (2026-12-30, `feat/display-polish`) — no nested cards; sections split by hairlines; the limit shows once, as a large green value next to its title (the slider's value box is hidden via `StyledSlider(showsValue:)`); Discharge sits next to the status line; the mode picker adds Custom while it is active, so a mode is always selected
* [x] **Content overflowing cards** (2026-12-30, `feat/display-polish`) — Menu Bar icon styles are a wrapping grid with resizable glyphs (the 5th card was cut off); Power rails / CPU metrics wrap (`metricGrid`) instead of widening the card; the Overview hero "100%" no longer breaks across lines; the last stock `ProgressView`s (CPU, calibration, benchmark) use `BrandProgressBar`
* [x] **Forced discharge looked like an unplug** (2026-12-30, `fix/smc-struct-layout`) — with `CHIE` = 08 macOS reports no adapter, so the controller's "unplugged" path cancelled the discharge it had just started, and after a relaunch it never noticed the drain and would not stop it at the limit. Discharge now counts as adapter present, the unplug event is ignored while discharging, and `start()` clears a discharge left by a previous run
* [x] **Fan loop wrote F0Md every tick in Auto** (2026-12-30, `fix/smc-struct-layout`) — Apple Silicon's normal fan mode is `system` (3); `ensureAuto` treated anything but `auto` (0) as needing a write, which the SMC rejected each tick. Now it only undoes `manual`
* [x] **Installed helpers kept spamming `fan_apply` errors** (2026-12-30, `fix/smc-struct-layout`) — the F0Md fix only takes effect in a new helper, and the protocol stayed at 8 so the app never offered one: bumped to 9 (app shows "Helper update available"); a repeating fan_apply error is logged once, then at most every 10 min
* [x] **App froze when macOS asked about app-group access** (2026-12-30, `fix/smc-struct-layout`) — writing widget-state.json on the main thread blocked in `open()` until the "access data from other apps" prompt was answered (quit and clicks timed out). All shared-container writes now go through `SharedContainer.write` on one serial utility queue, flushed on quit
* [x] Verified on this Mac (2026-12-30) after reinstalling the helper: `CHTE` = 01 holds charging off at 100%, and with Automatic Discharge `CHIE` = 08 runs the Mac on battery while plugged in
* [x] **Fan curve editor readable** (2026-12-30, `feat/display-polish`) — was a bare line with unlabeled dots ("這太難了吧"). Now: plain mode names (System / Fixed speed / By temperature), presets first (Quiet / Balanced / Cool / Full speed, Custom when edited), labelled axes (°C, % of max speed), area fill, a "Now 68°" marker with the speed it gives, a value bubble while dragging, a one-line "Now … → fans about … rpm" summary, and "Not applied yet" before Apply
* [x] **Overview like a spec sheet + history charts** (2026-12-30, `feat/display-polish`) — Battery Specs / Battery Health / Power Adapter as label–value rows; a History section (1 h / 6 h / 24 h) with Battery Level (limit as a dashed line), Temperature, Power Consumption (average line) and Maximum Capacity charts, from a new per-minute `LiveHistory` (24 h, on disk, tested). During a forced discharge the adapter now shows as plugged in ("paused") instead of "Unplugged"/"Not connected" next to "Mac on adapter"
* [x] **Power flow as bands** (2026-12-30, `feat/display-polish`) — `PowerSankeyView`: adapter/battery on the left, battery/Mac on the right, each band as wide as its watts with the number on it; system load now measured from SMC `PSTR` every 10 s (works on the adapter too, no helper), so the split shows while plugged in
* [x] **Overview dashboard layout** (2026-12-30, `feat/display-polish`) — no hero repeating numbers; spec sheets in one equal-height row; two chart columns (level / cycles, temperature / capacity) plus a narrow right column with the power flow and power chart; chart title + value on the page, chart in its own box; flow bands line up with full-height tiles, trickle flows dropped, tiles sized for large text; 24-hour axis times
* [x] **Charge Control layout** (2026-12-30, `feat/display-polish`) — one row per feature (icon, title, ⓘ, control) with a grey status panel under it; editable limit number + slider; Sailing "will sail to N%"; Heat Protection moved here with threshold and current temperature; Top Up with 2/4/8 h; Calibration steps + last run; page fills the window width. Overview spec cards now share one height (`MetricCard(fillsHeight:)`)
* [x] **Settings pages share the Charge Control look** (2026-12-30, `feat/display-polish`) — `SettingsPage` shell (full width, spacing instead of dividers) and `.settingsPanel()`; `SectionRow`/`StatusPill`/`GroupedCard` restyled so Safety, Alerts, Schedule, Menu Bar, Notifications and General match; Safety points to Heat Protection on Charge Control instead of a second copy and its panels show live state; notification panels say what each switch does; Text Size is a pill picker. Popover: no own background or wider frame, so no strip of material beside the content
* [x] **Popover: pill row + explanation card** (2026-12-30, `feat/display-polish`) — Limit / Discharge / Top Up / Open pills (tinted when on); one card only when something needs explaining (above the limit and why, draining, topping up, heat pause, macOS overriding with Check); slider below; short header status
* [x] **Popover built around the battery** (2026-12-30, `feat/display-polish`) — the charge bar is the limit control (white marker, drag in 5% steps; charge above the limit in orange); Discharge / Top Up as one grouped control with timed actions in a ⋯ menu; fits at the largest text size; card wording matches the real state (Discharge on above the limit reads as draining); health as a labelled chip (a bare "89" ring read as charge); stats rows on one baseline with quiet icons
* [x] **Open Wattly did nothing** (2026-12-30, `feat/display-polish`) — `showMainWindow` looked for a window named exactly "main" but SwiftUI names it "main-AppWindow-N"; matches the prefix, deminiaturizes, and reopens a closed window via `openWindow`
* [x] **Menu bar icon picker in the popover** (2026-12-30, `feat/display-polish`) — Icon button in the footer with the current glyph; menu of the five styles with previews
* [x] **Overview right column lined up; average line readable** (2026-12-30, `feat/display-polish`) — Power Flow uses the same header + box as the charts (shows — until measured); average rule above the line with a solid label
* [x] **Insights charts overlapped** (2026-12-30, `feat/display-polish`) — three caption-size y labels, greedy dates, 170 pt charts, brand green only, "needs a few days" instead of a one-day flat line

## Step 40: Learned top-up, global shortcuts, widget buttons (2026-12-30, `feat/learned-topup-hotkeys`)

* [x] **Learned top-up** (2026-12-30, `feat/learned-topup-hotkeys`) — `UnplugPattern` (WattlyKit) records unplugs that end a plug-in of an hour or more (a forced discharge is not an unplug); after 3 agreeing mornings (weekdays and weekends apart, within ±45 min, 60% of mornings) it predicts the early side of the usual time; `AppViewModel.evaluateLearnedTopUp` starts a `ChargeOverride(readyBy:)` 45–150 min ahead (2 min per %), once a day, back to the limit on unplug or 90 min after. Charge Control → Learned Top Up (off by default) shows learning progress / next time; popover card explains it. `UnplugPatternTests` (12)
* [x] **Global keyboard shortcuts** (2026-12-30, `feat/learned-topup-hotkeys`) — `GlobalHotKeys` (Carbon `RegisterEventHotKey`, no Accessibility permission): ⌃⌥⌘B popover, ⌃⌥⌘L charge control, ⌃⌥⌘T top-up; General → Keyboard Shortcuts switch and list
* [x] **Widget buttons** (2026-12-30, `feat/learned-topup-hotkeys`) — Charge Controls widget (small/medium): %, bar with limit marker, Top Up and Discharge buttons. Widget intents write a one-time request (nonce, time) into the App Group container and post a Darwin notification as a wake-up; the app acts only on a fresh (≤15 s), unseen request and deletes it, so the notification alone does nothing (`WidgetCommand`); then reloads the widget. `WidgetSharedState` gained optional topUpActive / dischargeEnabled / supportsDischarge
* [x] **Top-ups couldn't start while the Mac slept** (2026-12-30, `feat/learned-topup-hotkeys`) — helper protocol v10 `scheduleChargeResume`: the helper (root) schedules a wake with `IOPMSchedulePowerEvent` and, at the time, clears the inhibit and forced-discharge keys; only allows charging, at most 24 h ahead, one request replaces the last. The app re-plans every 2 min and before sleep. Needs the helper reinstalled
* [x] **More insights** (2026-12-30, `feat/insights-more`) — four new Insights cards: charging habits (charges/week, typical start→end, share reaching 100%, average power), time at high charge (≥80%, ≥95%, average, last 24 h), temperature (average, highest, time ≥35 °C), power use by hour (last 48 h, peak hour); the summary adds when health is likely to reach 80%. Logic in `WattlyKit/BatteryInsights.swift`, `BatteryInsightsTests` (9). Checked on screen
* [x] **Insights capacity chart label overlapped the axis / ran off the edge** (2026-12-30, `fix/helper-version-after-reinstall`) — the design-capacity note is now a legend above the chart instead of an annotation, chart cards get more room (20 pt left, 12 pt right, 10 pt between axis numbers and plot), and the cards sit two per row when the window is wide enough (one per row below 760 pt) (`InsightsTab.swift`). Checked on screen
* [x] **Helper page kept saying "update available" after a reinstall** (2026-12-30, `fix/helper-version-after-reinstall`) — after SMJobBless the app only re-read the helper version when charge control was off, so it showed the old v8 until relaunch. `reconnectHelperWhenReady()` in `AppViewModel.swift` now always reconnects, re-reads the version and re-plans the wake
* [x] **Battery charged to 100% while the Mac slept** (2026-12-30, `fix/watchdog-ignores-sleep`) — the helper watchdog reset charging after 30 s without a heartbeat, timed on the wall clock; asleep, the app sends none, so the first dark wake cleared CHTE/CHIE (pmset log: asleep 19:47 at 95%, Using AC 20:21, 100% by 20:53). Now `HeartbeatMonitor` (WattlyKit) times heartbeats on the uptime clock and gives 120 s of grace after any sleep; helper protocol v11. `HeartbeatMonitorTests` (5)
* [x] **Charge control lost after a helper restart** (2026-12-30, `fix/watchdog-ignores-sleep`) — the helper clears CHTE/CHIE when it restarts (reinstall, update, crash), but the app kept its cached "inhibiting" flag and never re-applied, so the Mac charged to 100% (seen 21:47 after the v11 reinstall). `ChargeLimitController.reconcileWithSMC()` now re-reads the keys on every 30 s check and re-applies on a mismatch. Verified: cleared CHIE by hand at 21:56:01, the app set it back by 21:56:33
* [x] **Power-flow widget lines not aligned** (2026-12-30, `fix/watchdog-ignores-sleep`) — the watts sat above the line, pushing the line below the icons' centre, and an unknown value showed a floating "—". The line now runs through the icon centres with the watts set into it; no value means a plain line
* [x] **Charge limit survives sleep, app and helper restarts** (2026-12-30, `fix/watchdog-ignores-sleep`)
  * Helper v12: the limit stays set when the app goes quiet, the helper restarts, or on SIGTERM; only a forced discharge, the MagSafe LED override and manual fans are undone (`Watchdog.releaseDischarge`). Normal charging returns after 24 h awake with no app (`HeartbeatMonitor`); uninstall still resets fully
  * The app reads the SMC as the source of truth (`reconcileWithSMC`) at start, on wake and every 30 s. Limit back within 5 s of a relaunch (was 40-60 s)
  * `SleepWakeHandler` uses `IORegisterForSystemPower` and holds the sleep (max 8 s) until "stop charging" has reached the SMC
* [ ] **Confirm overnight hold on hardware** — after reinstalling the v12 helper: leave the Mac asleep on AC above the limit and check it hasn't charged by morning
* [ ] **Verify learned top-up overnight on hardware** — after reinstalling the v10 helper: three mornings of unplugs, then confirm the Mac wakes and charges before the usual time (audit log `scheduleChargeResume` / `chargeResume`)
* [x] **Schedules charge while the Mac sleeps too** (2026-12-30, `feat/learned-topup-hotkeys`) — `ScheduleController.nextChargeStart` (a charge window opening or a ready-by charge starting, next 24 h); the helper wakes at whichever comes first, that or the learned top-up. `ScheduleNextChargeStartTests` (4)
* [x] **Localize the widget** (2026-12-30, `feat/widget-zh-hant`) — `Sources/WattlyWidget/Resources/Localizable.xcstrings` (zh-Hant, every widget name, description, label and status); runtime strings go through `String(localized:)` / `widgetL()` in `WidgetDesignTokens.swift`
* [x] **Widget layout pass** (2026-12-30, `feat/widget-zh-hant`) — all 16 widgets rendered offline (dark and light) and fixed: one layout for every metric (`WidgetComponents.swift`); medium sizes fill the right half with a 24-hour chart (temperature, watts, percent) or a detail panel; trend charts fit their range and space samples evenly, ending at today's reading; the dashboard shows live health and capacity instead of yesterday's sample; Charge Status says 放電中 while discharging; the light-mode background was fixed dark, leaving black text unreadable

## Step 41: Phone apps — charging watts & cable info on iPhone and Android (2026-12-30, `feat/mobile-apps`)

> Request: a phone app showing charging detail (瓦數 watts, 線材 cable) built on Wattly, for iPhone and Android.
> Platform limits decide the design: Android's BatteryManager exposes live voltage/current, so watts are
> measured on the phone. iOS exposes only battery % and charging state (no watts, no cable), so the iPhone
> app estimates watts from % change and gets real cable/PD data by linking to Wattly on a Mac.

* [x] **Android app** (2026-12-30, `feat/mobile-apps`) — `mobile/android`, Kotlin + Compose: live W/V/A, °C,
  plug type, charger rating (max charging current/voltage extras), health, cycles, time to full, 5-min chart,
  session stats, bottleneck diagnosis (`core/Diagnosis.kt`), cable tester, zh-TW. 21 JVM unit tests; checked on
  the emulator (live screen, zh-TW, a full cable test).
* [x] **WattlyLinkKit + Mac server** (2026-12-30, `feat/mobile-apps`) — `Sources/WattlyLinkKit` (snapshot, wire
  protocol, Bonjour server/client, 8 tests); Mac: `PhoneLink.swift` + Settings › General › iPhone App (off by
  default, 6-digit pairing code), zh-Hant strings.
* [x] **iOS app** (2026-12-30, `feat/mobile-apps`) — `mobile/ios` (XcodeGen), SwiftUI: estimated W from 1% step
  timing × model capacity, %/min, time to 80/100%, thermal/Low Power; Mac tab finds Macs, pairs, shows ports,
  cable e-marker, PD profiles and highlights the iPhone's port. zh-Hant. 5 estimator tests; checked in the
  simulator against a demo Mac server.
* [x] **Link: rate-limit code guessing** (2026-12-30, `feat/mobile-apps`) — `AttemptLimiter` in
  `LinkProtocol.swift`: after 5 wrong codes, lockout 5 s doubling to 1 h; failures fade one per 10 min, a correct code does not reset them (the paired phone polling cannot launder guesses), a new code does; max 8 open connections in `LinkServer`.
* [x] **Measured iPhone watts via the Mac** (2026-12-30, `feat/mobile-apps`) — iOS gives apps no power data, so
  the Mac reads a USB-connected iPhone's own `AppleSmartBattery` report through libimobiledevice
  (`USBKit/ConnectedPhone.swift`, parser tested on a real iPhone 16 report): charger input, battery and phone-load
  watts, V/A, negotiated charger, health, cycles, slow-charging flags. Shared as `LinkSnapshot.phones`; the iPhone
  tab shows these measured numbers instead of the estimate while paired and plugged in. Mac only reads phones while
  "Share with iPhone" is on.
* [x] **iPhone app icon** (2026-12-30, `feat/mobile-apps`) — full-bleed `mobile/ios/icon-ios.svg`; the Mac-style
  logo with transparent margin showed a white frame on iOS.
* [x] **iPad** (2026-12-30, `feat/mobile-apps`) — universal app (`TARGETED_DEVICE_FAMILY 1,2`, all iPad
  orientations), iPad wording and tab label, readable-width cards, 8000 mAh fallback for unknown iPads; checked on
  the iPad Air 11" simulator in portrait and landscape. The Mac reader already reads USB-connected iPads.
* [x] **iPhone-only estimate showed nothing** (2026-12-30, `feat/mobile-apps`) — after +10% on a wall charger the
  iPhone tab stayed at "--". Causes: iOS pauses the app in the background, newer iOS reports the level in 5% steps,
  and steps more than 15 min apart were thrown away. `ChargeRateEstimator` now keeps state across background and
  relaunch (UserDefaults), shows a rough average when it missed the step times, a precise rate when it saw two
  steps happen, and detects the step size; tests in `ChargeRateEstimatorTests`.
* [ ] **Bundle the iPhone reader instead of Homebrew** — today the Mac needs `brew install libimobiledevice`.
  Shipping it inside the app (LGPL, dynamic link) or calling Apple's MobileDevice.framework needs a
  packaging/licensing decision.
* [ ] **Link: encrypt and authenticate the Mac** — the code and snapshot travel in cleartext on the LAN and the
  phone trusts the Bonjour name, so a fake "Mac" could collect the code. Impact is low (read-only charging data,
  opt-in), but the fix is a design project: PAKE pairing (a 6-digit code as a TLS-PSK is brute-forceable offline)
  that yields a long-term key, then TLS-PSK on `NWListener`/`NWConnection` with the Mac's key pinned. Until then
  the app sends the code automatically to the last Mac (needed for measured watts on the iPhone tab) and the
  link carries no device names (phones are sent as "iPhone"/"iPad").
* [ ] **Check on real hardware** — needs the user's devices: Android watts/sign on their phone model; iPhone
  estimate vs. a USB-C meter; Mac link with the iPhone actually plugged into the Mac (which port the device tree
  lands on when a charger is on another port).
* [ ] **Store release** — needs the user's developer accounts: signing, Play Console / App Store Connect
  listings, privacy labels (no data collected), icons/screenshots.
