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

* [ ] **Power source notification handler (replace polling)**
  * Use `IOPSNotificationCreateRunLoopSource` for event-driven updates:
    ```swift
    let source = IOPSNotificationCreateRunLoopSource({ _ in
        // Read power source info, update state
    }, nil)
    CFRunLoopAddSource(CFRunLoopGetCurrent(), source?.takeRetainedValue(), .defaultMode)
    ```
  * Detect: AC connected → check if should inhibit charging
  * Detect: AC disconnected → no action needed
  * Detect: charging state changed → update UI

* [ ] **Charge limit controller**
  * On AC connect: if current % >= limit, send `setInhibitCharging(true)` via XPC
  * On battery drop below limit: send `setInhibitCharging(false)` via XPC
  * Hysteresis: don't toggle rapidly — use 2% buffer (e.g. stop at 80%, resume at 78%)
  * Apple Silicon note: only 80% and 100% are reliably enforced by firmware; for other values, use active toggle approach

* [ ] **SMC write implementation (in helper)**
  * Intel — `BCLM` key:
    * Data type: `ui8` (unsigned 8-bit)
    * Write target percentage (account for ~3% overshoot: to display 80%, write 77)
    * Also set `BFCL` to match MagSafe LED behavior
  * Apple Silicon — `CH0B` / `CH0C` keys:
    * `CH0C` preferred (more consistent, requires firmware >= 13.0)
    * Write `00` to enable charging, non-zero to disable
    * `CH0I`: write `01` to force discharge, `00` to stop discharge
    * Handle edge case: `CH0B` can trigger charging during sleep

* [ ] **Sleep/wake handler**
  * Register for `NSWorkspace.willSleepNotification` / `didWakeNotification`
  * On sleep: pause all monitoring, no SMC writes
  * On wake: re-read battery state, re-apply limit if needed
  * On wake from sleep with Apple Silicon: re-check CH0C (may reset during sleep)

* [ ] **Battery state model**
  ```swift
  struct BatteryStatus: Codable {
      let currentPercent: Int
      let maxCapacity: Int           // mAh
      let designCapacity: Int        // mAh
      let cycleCount: Int
      let temperature: Double        // Celsius
      let voltage: Double            // Volts
      let amperage: Double           // mA
      let isCharging: Bool
      let isACConnected: Bool
      let healthPercent: Double      // maxCapacity / designCapacity * 100
      let timeToFull: Int?           // minutes
      let timeToEmpty: Int?          // minutes
      let chargeLimitActive: Bool
      let chargeLimitPercent: Int?
      let inhibitChargingActive: Bool
      let hardwareSupport: HardwareSupport // .full / .partial / .readOnly
  }
  ```

---

## Step 3: UI Development (SwiftUI)

> Build a minimal, native-feeling menu bar app.

* [ ] **Menu bar app wrapper**
  * `@main` App with `MenuBarExtra` (macOS 13+) or `NSStatusItem` fallback
  * No Dock icon (`LSUIElement = true` in Info.plist)
  * Dynamic icon: battery outline with fill level, overlay for limit-active / error states

* [ ] **Popover — main view**
  * Current battery % (large, prominent)
  * Charge limit slider (20–100%, snapping to 5% increments)
  * "Inhibit Charging" toggle (disabled + tooltip if unsupported)
  * Power source indicator (AC / Battery)
  * "Experimental" badge on control features
  * Settings gear icon → preferences

* [ ] **Popover — stats view**
  * Health: `maxCapacity / designCapacity` as percentage + bar
  * Cycle count (with context: "X of ~1000 recommended")
  * Temperature gauge (green < 35C, yellow < 40C, red >= 40C)
  * Voltage + amperage (collapsible detail)

* [ ] **Preferences window**
  * General: Launch at login, charge limit default
  * Safety: Hard floor for discharge (default 20%), auto-reset on quit
  * Advanced: Enable/disable experimental features, diagnostics export
  * About: Version, helper version, hardware support status

* [ ] **Permissions flow**
  * First launch: explain why admin password is needed to install helper
  * Show "Install Helper" button → trigger `SMAppService.register()`
  * Handle denial gracefully → run in read-only mode
  * Show helper status in preferences (installed / not installed / version mismatch)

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
