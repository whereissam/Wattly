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

* [ ] **Code signing setup** *(requires Xcode project — deferred to app bundling)*
  * Helper Info.plist: `SMAuthorizedClients` → `identifier "com.aidente.app" and anchor apple generic`
  * App Info.plist: `SMPrivilegedExecutables` → `identifier "com.aidente.helper" and anchor apple generic`
  * Embed Info.plist into helper binary via "Create Info.plist Section in Binary" build setting
  * Sign helper separately from main app

* [x] **Safety mechanisms in helper**
  * Watchdog timer: 30s heartbeat timeout → `resetToSafeState()` (Watchdog.swift)
  * Signal handlers: SIGTERM/SIGINT/SIGHUP → reset + exit (main.swift)
  * Refuses writes for unsupported hardware (HelperService.swift)
  * Rate limit: 5s minimum between SMC writes (HelperService.swift)
  * Audit log: ring buffer of last 1000 entries in `~/Library/Logs/Aidente/audit.log` (AuditLog.swift)
  * Resets to safe state on startup (in case previous run crashed mid-write)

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

---

## Step 4: Safety, Logging & Diagnostics

> Make the app trustworthy and debuggable.

* [ ] **Local audit log**
  * Ring buffer: last 1000 entries, stored in `~/Library/Logs/Aidente/`
  * Log format: `[timestamp] [source] [action] [key] [old_value] [new_value] [result]`
  * Viewable from Diagnostics panel in preferences

* [ ] **Diagnostics export**
  * One-click "Export Diagnostics" button → generates a `.txt` file with:
    * Hardware model + chip family
    * macOS version + build number
    * Detected SMC keys + current values (read-only)
    * Last 100 audit log entries
    * Helper version + status
  * Paste-friendly for GitHub issues

* [ ] **Error recovery**
  * Helper crash: launchd auto-restarts (`KeepAlive: true`), helper resets charging on startup
  * App crash: helper watchdog detects missing heartbeat, resets to default
  * Manual reset: "Reset to Default" button in preferences (always accessible)

* [ ] **Dark mode**
  * Use system semantic colors exclusively (`NSColor.labelColor`, etc.)
  * SF Symbols for all icons (auto-adapt to appearance)

---

## Step 5: Distribution & QA

> Ship a trustworthy, installable artifact.

* [ ] **Code signing + notarization**
  * Developer ID certificate for both app and helper
  * `xcrun notarytool submit` for direct distribution
  * Staple ticket to .dmg

* [ ] **Installer**
  * .dmg with drag-to-Applications
  * First launch triggers helper install via `SMAppService`

* [ ] **Uninstaller**
  * Menu item: "Uninstall Helper & Reset"
  * Calls `SMAppService.daemon(...).unregister()`
  * Resets all SMC keys to default
  * Removes audit logs
  * Optionally removes app from /Applications

* [ ] **QA test scenarios**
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
