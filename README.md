# Aidente

A lightweight, native macOS menu bar utility that extends battery longevity through charge limiting, real-time analytics, and honest hardware reporting.

Safely influence macOS charging behavior when possible, and otherwise inform users clearly.

## Features

### P0: Read-Only MVP (ship first, always safe)

* **Menu Bar App** — lives in the top bar with a popover, no Dock icon.
* **Battery Stats** — current %, cycle count, health (design vs max capacity), temperature.
* **Power Source Events** — real-time AC/battery detection via IOKit notifications (no polling).
* **Hardware Detection** — identifies chip family + model, reports supported/partial/unsupported.
* **Dry Run Mode** — shows what the app *would* do without writing to SMC.

### P1: Charge Control (behind "Experimental" toggle)

* **Charge Limiting** — set a custom threshold (e.g. 80%). Uses best available mechanism (hardware key on Intel, active toggle on Apple Silicon) with clear indication of active method.
* **Inhibit Charging** — prevent charging while AC is connected. Auto-disables on sleep, on high temperature, and never drains below a user-configurable hard floor (default 20%).
* **Privileged Helper** — signed, versioned daemon with minimal API surface. Auto-resets charging on crash.

### P2: Analytics & Polish

* **Dashboard** — visual battery health, cycle count trend, temperature gauge.
* **Dynamic Status Icons** — menu bar icon reflects charging state / limit active / error.
* **Notifications** — alert on limit reached, high temperature, or helper crash.
* **Diagnostics Panel** — detected SMC keys, last write attempt, current charging state.

## Compatibility

| Chip Family      | macOS Versions  | Charge Limit | Inhibit Charging | Force Discharge | Status       |
|------------------|-----------------|:------------:|:----------------:|:---------------:|--------------|
| Intel (2016+)    | 12 Monterey+    | BCLM (hw)    | N/A              | N/A             | Best effort  |
| Apple Silicon M1 | 13 Ventura+     | CH0B/CH0C    | CH0C             | CH0I            | Best effort  |
| Apple Silicon M2 | 13 Ventura+     | CH0B/CH0C    | CH0C             | CH0I            | Best effort  |
| Apple Silicon M3 | 14 Sonoma+      | CH0B/CH0C    | CH0C             | CH0I            | Best effort  |
| Apple Silicon M4 | 15 Sequoia+     | CH0B/CH0C    | CH0C             | CH0I            | Experimental |

> **Known risk (M4 / macOS 15.5+):** SMC firmware updates can silently break charge limiting. Firmware persists across OS downgrades.

## Non-Goals

* We do **not** promise support for every Mac model or every macOS release.
* We do **not** replace Apple's built-in battery management — we complement it.
* We do **not** provide warranty or guarantee that SMC writes are safe on untested hardware.
* We will **not** build cloud sync, accounts, or telemetry.

## Technical Stack

* **Language:** Swift 6.0+ with strict concurrency
* **UI:** SwiftUI (macOS 14+)
* **System:** IOKit for SMC access + battery reading
* **Privileges:** `SMAppService` daemon (macOS 13+)
* **Distribution:** Direct download (notarized with Developer ID)

## Safety Policies

* Never write to unknown or undocumented SMC keys.
* Never write while system is sleeping.
* Never write repeatedly in short intervals (minimum 5s between writes).
* Always prefer read-only when hardware is unrecognized.
* Refuse writes on unsupported models — fail closed, not open.
* Log every SMC write with timestamp, key, old value, new value.
* Auto-reset to default charging on: helper crash, app quit, system shutdown, uninstall.

## Security

* **XPC Authentication:** Helper only accepts signed XPC requests from the host app.
* **Minimal API:** Helper exposes exactly 4 operations: `getStatus`, `setChargeLimit`, `setInhibitCharging`, `resetToDefault`.
* **Audit Log:** Local, user-viewable log of all privileged operations.
* **Uninstaller:** Clean removal — unregister daemon, reset SMC keys, remove logs.
* **Code Signing + Notarization:** Required even for OSS distribution.

## Project Structure

```
Sources/
  Aidente/          — main menu bar app (SwiftUI)
  AidenteHelper/    — privileged daemon (XPC service)
  SMCKit/           — C/Swift wrapper for SMC access
  BatteryKit/       — battery reading abstraction (IOKit)
docs/
  todo.md           — development checklist
  hardware-notes.md — per-model SMC key findings
```

## Acceptance Criteria

* Menu bar updates within 3s of power source change.
* Helper install/uninstall leaves system in a known-good state (charging re-enabled).
* If app or daemon crashes, charging returns to default within 10s.
* No polling wakeups during sleep.
* Battery stats refresh: every 30s while charging, every 60s on battery, never during sleep.

## Related Projects

* [bclm](https://github.com/zackelia/bclm) — Intel BCLM wrapper (Swift)
* [battery](https://github.com/actuallymentor/battery) — CLI/GUI for Apple Silicon
* [batt](https://github.com/charlie0129/batt) — Go-based daemon for Apple Silicon
* [AlDente](https://github.com/AppHouseKitchen/AlDente-Charge-Limiter) — open-source battery limiter

> [!CAUTION]
> **Testing is dangerous.** Writing the wrong value to an unknown SMC key can interfere with fan control, thermal throttling, or damage hardware. Only write to documented keys from verified open-source projects.

## License

TBD
