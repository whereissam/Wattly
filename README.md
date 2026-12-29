# Wattly

A lightweight, native macOS menu bar utility that extends battery longevity through charge limiting, real-time analytics, and honest hardware reporting.

Safely influence macOS charging behavior when possible, and otherwise inform users clearly.

## Features

### Battery Monitoring

* **Menu Bar App** — lives in the top bar with a popover, no Dock icon.
* **Battery Stats** — current %, cycle count, health (design vs max capacity), temperature, voltage, amperage, wattage.
* **Power Source Events** — real-time AC/battery detection via IOKit push notifications (no polling).
* **Hardware Detection** — identifies chip family + model, reports what's supported on your Mac.

### Charge Control

* **Charge Limiting** — set a custom threshold (e.g. 80%). Uses the best available mechanism for your hardware with clear indication of what's active.
* **Sailing Mode** — let the battery float in a range (e.g. 75–80%) instead of hard-stopping, reducing micro-cycles and SMC write frequency.
* **Heat Protection** — automatically pauses charging when battery temperature is too high or system thermal state is serious/critical.
* **Inhibit Charging** — prevent charging while AC is connected. Auto-disables on sleep and never drains below a configurable floor (default 20%).
* **Temporary Override** — need to charge to 100% for a trip? Set a 2h/4h/8h override that automatically reverts. Persists across restarts.
* **Recommended Battery Care** — one toggle applies safe defaults (80% limit, sailing, heat protection) for users who don't want to tune settings.

### Fan Control (Apple Silicon)

* **Manual & Curve Control** — hold fans at a fixed RPM or drive them from an editable temperature→RPM curve, with Quiet/Full presets.
* **Interactive Curve Editor** — drag points to shape the curve; hysteresis and slew-rate limiting keep fan changes smooth.
* **Always-On Thermal Safety Guard** — a root-side loop forces fans back to system control if any sensor exceeds the ceiling (100C base, 110C for Apple Silicon hot-spot sensors); losing temperature visibility counts as unsafe. Cannot be disabled.
* **Never Leaves a Brick** — system fan control is restored on app quit, helper crash, and uninstall; crash residue is reconciled on startup.
* **Capability-Aware** — fanless Macs (MacBook Air) are detected and the feature degrades gracefully.

### Power & Thermal Telemetry

* **Thermal Pressure** — live macOS thermal pressure level (nominal → critical).
* **CPU Throttling** — actual CPU speed-limit percentage via `pmset` (the only public, non-root source on Apple Silicon), plus scheduler limit and available cores.
* **Power Rails** — system, adapter (DC-in), and input power, voltage, and current read directly from the SMC.
* **No Helper Required** — all telemetry is unprivileged; it works the moment the app launches.

### Control Confidence & Write Verification

* **Post-Write Verification** — after every SMC write, reads back the key to confirm it was accepted. If macOS overrides the write, retries once.
* **Confidence Indicator** — popover shows a yellow warning when control is degraded (macOS override detected).
* **Automatic Recovery** — re-attempts verification every 60s while degraded, promotes back to full on success.
* **Degraded Notification** — alerts the user after 10 minutes of degraded control.

### Battery Calibration

* **Automated 3-Phase Cycle** — charge to 100%, discharge to floor, recharge to 100%. Recalibrates the battery gauge.
* **Safety Preconditions** — requires AC connected, temperature < 40C, thermal state nominal/fair, health > 70% before starting.
* **Continuous Monitoring** — aborts automatically if conditions become unsafe mid-cycle (AC lost, temp spike, thermal pressure).
* **Crash Recovery** — calibration state persists to disk, resumes on app restart.
* **Sleep Prevention** — keeps Mac awake during discharge phase via IOPMAssertion.

### Battery Insights

* **Daily Data Collection** — records capacity, cycle count, and health once per calendar day (365-day rolling window).
* **Health Trends** — 30-day and 90-day health deltas displayed in the Insights tab and menu bar popover.
* **Degradation Estimates** — estimated monthly/yearly health loss based on observed data.
* **Capacity History** — browse recent daily samples with max/design capacity and health %.

### Smart Alerts

* **Contextual Notifications** — opt-in alerts for high cycle count (>900), low health (<80%), elevated temperature, and rapid degradation.
* **Rate Limited** — each alert type fires at most once per 24 hours.

### Alerts (Thermal & Performance)

* **Configurable Rules** — watch thermal pressure, CPU throttling, or battery temperature; fire a macOS notification when a condition is sustained.
* **Edge-Triggered Engine** — per-rule debounce, cooldown, and optional "resolved" notifications prevent spam.
* **Live Readings + History** — the Alerts tab shows current values and a list of recently fired/resolved alerts. Runs whenever the app is open; no helper required.

### Desktop Widgets

* **Configurable Metric Widget** — add any of 12 battery metrics as a standalone macOS desktop widget. Pick the metric from the widget editor.
* **12 Metrics Available** — Battery Level, Battery Health, Temperature, Cycles, Time Remaining, Power Adapter, Power Consumption, Power Flow, Maximum Capacity, Charge Status, Last Calibration, Battery Specs.
* **Small + Medium Sizes** — each metric adapts its layout to the widget size. Small shows key values; medium adds sparklines, details, or Sankey diagrams.
* **Legacy Widgets** — three pre-built static widgets (Battery Status, Health Trend, Full Dashboard) remain for backward compatibility.

### System Integration

* **Siri Shortcuts** — App Intents for setting charge limit, getting battery state, starting calibration, and toggling charging.
* **Notifications** — charge limit reached, heat protection, calibration progress, control degraded, smart alerts.
* **Menu Bar Customization** — show/hide percentage, wattage, configurable update interval.
* **Launch at Login** — via SMAppService.

### Analytics & Diagnostics

* **Dashboard** — visual battery health ring with trend delta, cycle count, temperature gauge.
* **Dynamic Status Icons** — menu bar icon reflects charging state, limit active, or error.
* **Audit Log** — local log of every SMC write with timestamps, keys, and values.
* **SMC Key Inspector** — view current values of all detected SMC keys.
* **Diagnostics Export** — one-click export of hardware, battery, settings, and log data for troubleshooting.

## Quick Start

Requirements: macOS 14+, Xcode 16 (Swift 6), and a Rust toolchain (`rustup`, for the SMC static library in `rust/smc`).

```bash
# Build (builds the Rust library first, then the Swift package)
make build

# Run the tests
make test

# Or build a release .app bundle + DMG
make app   # same as ./scripts/build.sh --release
```

Building with plain `swift build` also works once `./scripts/build-rust.sh` has been run once.
The privileged helper only installs from a signed build. Sign with any Apple-issued certificate you have (a free Apple Development one works; no provisioning profile needed):

```bash
security find-identity -v -p codesigning   # pick an identity
./scripts/build.sh --release --sign "Apple Development: Your Name (XXXXXXXXXX)"
```

1. Drag `Wattly.app` to `/Applications` and launch it.
2. Click the battery icon in the menu bar.
3. Go to **Settings > Advanced** and install the helper daemon.
4. Enable **Experimental Features** to unlock charge control.
5. Toggle **Recommended Battery Care** in **Settings > General** for safe defaults, or configure manually.

See [docs/usage.md](docs/usage.md) for the full usage guide.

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
* Verify every write by reading back the key — degrade confidence if overridden.
* Auto-reset to default charging on: helper crash, app quit, system shutdown, uninstall.
* Enforce preconditions before calibration and abort on unsafe conditions mid-cycle.
* Restore system fan control on helper crash, app quit, shutdown, and uninstall; an undisableable thermal guard reverts manual fan control above the temperature ceiling, and treats loss of sensor visibility as unsafe.

## Security

* **XPC Authentication:** Helper only accepts signed XPC requests from the host app.
* **Minimal API:** Helper exposes a small set of operations: `getStatus`, `setChargeLimit`, `setInhibitCharging`, `resetToDefault`, `readSMCKey`, `getFanInfo`, `setFanPolicy`, plus diagnostics.
* **Audit Log:** Local, user-viewable log of all privileged operations.
* **Uninstaller:** Clean removal — unregister daemon, reset SMC keys, remove logs.
* **Code Signing + Notarization:** Required even for OSS distribution.

## Project Structure

```
Sources/
  CSMCKit/          — pure C interface to AppleSMC (IOKit)
  SMCKit/           — Swift overlay for SMC access
  BatteryKit/       — battery reading abstraction (IOKit)
  WattlyKit/       — core logic: hardware detection, control, calibration, insights
  WattlyHelper/    — privileged daemon (XPC service)
  Wattly/          — SwiftUI menu bar app
  WattlyWidget/    — WidgetKit extension (desktop widgets)
  wattly/      — CLI prototype for testing
docs/
  usage.md          — user guide
  todo.md           — development checklist
  architecture.md   — system architecture
  hardware-notes.md — per-model SMC key findings
```

## Acceptance Criteria

* Menu bar updates within 3s of power source change.
* Helper install/uninstall leaves system in a known-good state (charging re-enabled).
* If app or daemon crashes, charging returns to default within 10s.
* No polling wakeups during sleep.
* Battery stats refresh: every 30s while charging, every 60s on battery, never during sleep.
* Post-write verification within 1s of every SMC write.
* Calibration aborts within 30s of unsafe conditions.
* Temporary overrides survive app restarts and expire correctly.

## Related Projects

* [bclm](https://github.com/zackelia/bclm) — Intel BCLM wrapper (Swift)
* [battery](https://github.com/actuallymentor/battery) — CLI/GUI for Apple Silicon
* [batt](https://github.com/charlie0129/batt) — Go-based daemon for Apple Silicon
* [AlDente](https://github.com/AppHouseKitchen/AlDente-Charge-Limiter) — open-source battery limiter

> [!CAUTION]
> **Testing is dangerous.** Writing the wrong value to an unknown SMC key can interfere with fan control, thermal throttling, or damage hardware. Only write to documented keys from verified open-source projects.

## License

Wattly is released under the [MIT License](LICENSE). It includes code and data
from other open-source projects; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
