# Usage Guide

## Building from Source

### Requirements

- macOS 14 (Sonoma) or later
- Xcode 15+ or Swift 6.0+ toolchain
- An Intel (2016+) or Apple Silicon Mac

### Build

```bash
# Debug build (app bundle + DMG)
./scripts/build.sh

# Release build + app bundle + DMG
./scripts/build.sh --release

# Release build with code signing
./scripts/build.sh --release --sign "Developer ID Application: ..."

# Release + sign + notarize
./scripts/build.sh --release --sign "..." --notarize
```

The build script produces `Aidente.app` in `.build/bundle/` and a `.dmg` installer.

> **Note:** Running the raw binary (`.build/debug/Aidente`) directly works for quick testing — the menu bar icon and main window will both appear. However, the helper daemon install requires a proper `.app` bundle. Use `./scripts/build.sh && open .build/bundle/Aidente.app` for full functionality including helper installation.

### Run (development)

```bash
# Build the .app bundle and launch it
./scripts/build.sh && open .build/bundle/Aidente.app

# Kill previous instance first if needed
killall Aidente 2>/dev/null; sleep 1; ./scripts/build.sh && open .build/bundle/Aidente.app
```

### Build with Xcode (via XcodeGen)

Opening `Package.swift` directly in Xcode and pressing Cmd+R builds the binary but does **not** produce a `.app` bundle, so the UI won't appear. Use the generated `.xcodeproj` instead.

#### One-time setup

```bash
# Install XcodeGen (if not already installed)
brew install xcodegen

# Generate the Xcode project
xcodegen generate
```

Re-run `xcodegen generate` whenever `project.yml` changes (e.g., new source files added, targets modified).

#### Add your Apple ID to Xcode

You need a **free Apple ID** for code signing. You do **not** need the paid Apple Developer Program ($99/year) or Xcode Cloud — those are only for App Store distribution and cloud CI/CD.

1. Open **Xcode > Settings > Accounts** (Cmd+,)
2. Click **+** at the bottom left and choose **Apple ID**
3. Sign in with your regular Apple ID (the same one you use for iCloud, App Store, etc.)

This creates a local development signing certificate automatically.

#### Open and run

```bash
open Aidente.xcodeproj
```

1. **Select the `Aidente` scheme** from the scheme picker in the toolbar.
2. **Set the run destination** to **My Mac**.
3. **Set code signing for the Aidente target:**
   1. In the left sidebar under **TARGETS**, click **Aidente**.
   2. Click the **Signing & Capabilities** tab at the top.
   3. You should see a **macOS** section with fields for Provisioning Profile, Team, and Signing Certificate.
   4. Click the word **"None"** next to **Team** (not "Provisioning Profile" — that is a different row above). A dropdown appears listing your available teams.
   5. Select your personal team (shown as "Your Name (Personal Team)").
   6. If clicking "None" next to Team does nothing, check for an **"Automatically manage signing"** checkbox — enable it first, then the Team dropdown becomes active.
4. **Set code signing for the AidenteWidget target:**
   1. In the left sidebar under **TARGETS**, click **AidenteWidget**.
   2. Repeat the same steps — click **Signing & Capabilities**, then set **Team** to the same personal team.
5. **Build & Run** (`Cmd+R`) — Xcode produces a real `.app` bundle in DerivedData with the widget extension embedded at `PlugIns/AidenteWidget.appex`.

> **Signing notes:**
> - A free Apple ID provides a development signing certificate — no paid membership needed.
> - You do **not** need Xcode Cloud, App Store Connect, or the Apple Developer Program for local development and widget testing.
> - Do **not** click "Import Profile..." or "Download Profile..." on the Provisioning Profile row — those are for enterprise/App Store distribution and are not needed here.
> - If Team shows "None" and is not clickable, go to **Xcode > Settings > Accounts** and verify your Apple ID is listed. If not, add it first (see above).
> - The helper daemon is **not** included in the Xcode project — use `build.sh` for full helper builds (see below).

> **Helper daemon and Xcode:** Xcode builds do not include the privileged helper daemon (`AidenteHelper`). The helper is only bundled by `build.sh`. To use the helper (required for charge control), build with `build.sh --sign` instead. See the [Install (release)](#install-release) section.

> **Widgets:** Desktop widgets require the app to be code-signed and launched as a real `.app` bundle. Building via Xcode with automatic signing is the easiest way to get widgets working. After launching the app once, right-click the desktop > **Edit Widgets** > search "Aidente".

#### Xcode vs. build script

| | `./scripts/build.sh` | Xcode (`Cmd+R`) |
|---|---|---|
| Produces `.app` bundle | Yes (in `.build/bundle/`) | Yes (in DerivedData) |
| Menu bar icon | Works | Works |
| Widget extension | Embedded in `.appex` | Embedded in `.appex` |
| Helper install | Requires signed `.app` | Not included |
| DMG installer | Yes | No |
| Code signing | `--sign` flag | Automatic via Xcode |
| Notarization | `--notarize` flag | Via **Product > Archive** |

For day-to-day development, Xcode's `Cmd+R` is the fastest workflow. Use `build.sh` for producing distributable builds with helper daemon and DMGs.

### Install (release)

The helper daemon requires **code signing**. Without signing, clicking "Install Helper" will fail with error `-67056` ("Codesigning failure loading plist").

```bash
# 1. Find your signing identity
security find-identity -v -p codesigning

# 2. Build with signing (replace with your identity from step 1)
./scripts/build.sh --release --sign "Apple Development: you@example.com"

# Alternative: ad-hoc sign an existing unsigned build
codesign -s - --force --deep .build/bundle/Aidente.app
```

Then:

1. Drag `Aidente.app` from `.build/bundle/` into `/Applications`.
2. Launch Aidente.

After launching, look for a **battery icon in the menu bar** (top-right of your screen, near Wi-Fi and clock icons). Click it to open the popover showing battery status and controls. The main window is also accessible from the Dock icon or by clicking **Open Aidente** in the popover.

### First launch

1. **Click the battery icon** in the menu bar to open the popover.
2. Click **Open Aidente** in the popover footer to open the main window.
3. Navigate to **Settings** in the sidebar and click **Install Helper** to install the privileged background daemon. macOS will show a "Background Items Added" notification — this is expected.
   - If you see **"Codesigning failure"** or error `-67056`, the app is not code-signed. Rebuild with `./scripts/build.sh --sign "Apple Development: ..."` (see [Install (release)](#install-release)).
4. Toggle **Enable charge control** ON in the Charge Control section.

---

## Getting Started

### Menu Bar Popover

Click the Aidente icon in the menu bar to see:

- **Battery percentage** (large display) with optional hardware percentage
- **Power source** (AC / Battery) and charging state
- **Health ring** — visual indicator of battery health, with a 30-day trend delta
- **Charge limit slider** — drag to set your desired limit (requires charge control enabled)
- **Control status** — shows current state (e.g., "Limit set to 80%", "Sailing at 80%")
- **Control confidence** — if macOS overrides your settings, a yellow warning appears
- **Discharge button** — discharge to your limit (supported hardware only)
- **Top Up** — temporarily charge to 100%, reverts on unplug
- **Power Flow** — animated diagram showing power flowing between AC, system, and battery

Bottom bar:
- **Stats** — detailed battery statistics (health, cycles, temperature, power data)
- **Open Aidente** — opens the main window
- **Quit** — exits the app (resets charging to default if configured)

### Main Window

The main window uses a sidebar with these sections:

**Battery:**
- **Dashboard** — card-based overview of battery level, health, temperature, cycles, power, and charge status
- **Charge Control** — charge limit slider, sailing mode, temporary override, and recommended mode
- **Fans** — manual fan speed, temperature→RPM curves, and live fan/temperature readout (Apple Silicon with fans)
- **Schedule** — time-based charge schedules
- **Safety** — hard floor, heat protection settings

**Analysis:**
- **Insights** — battery health trends, cycle count history, degradation estimates
- **Calibration** — full charge-discharge-recharge cycle to recalibrate battery gauge

**App:**
- **Settings** — charge control toggle, helper daemon, appearance, menu bar, startup, sleep/quit, MagSafe LED, notifications
- **Diagnostics** — audit log, SMC key values, helper diagnostics

---

## Settings

Navigate to **Settings** in the sidebar.

### Charge Control

**Enable charge control** — must be enabled before any charge limiting works. This is a safety gate to ensure users consciously opt in to SMC writes. Requires the helper daemon to be installed.

### Helper Daemon

Install or uninstall the privileged background helper. The helper is required for all charge control features. Shows connection status, version, and version mismatch warnings. Supports reinstalling to update the helper.

> **Important:** The helper requires a signed `.app` bundle. The Install button is disabled when running the raw debug binary.

### Appearance

**Text Size** — adjusts text size throughout the app (Small, Default, Large, Extra Large).

### Menu Bar

Customize what's shown in the menu bar icon and popover:
- **Show battery percentage** — display battery % next to the menu bar icon
- **Show power (watts)** — display current power draw next to the menu bar icon
- **Show hardware battery percentage** — show the raw hardware % alongside the macOS-smoothed value
- **Show power flow diagram** — animated diagram of power flow in the popover
- **Update interval** — how often the menu bar refreshes (1s / 5s / 15s / 30s)

### Startup

**Launch at Login** — start Aidente automatically when you log in.

### Sleep & Quit

- **Stop charging when sleeping** — inhibit charging when the Mac goes to sleep, preventing overnight charging to 100%
- **Keep charging state on quit** — charging remains paused even after quitting (Apple Silicon only)
- **Prevent sleep until limit reached** — keeps the Mac awake while charging toward the limit (auto-releases after 4 hours)

### MagSafe LED

**Control MagSafe LED color** — green when limit reached, orange while charging toward limit. Only shown on supported hardware.

### Notifications

- **Enable notifications** — get notified when charge limits are reached, heat protection activates, and calibration progresses
- **Smart battery alerts** — contextual alerts for high cycle count (>900), low health (<80%), elevated temperature (>40C), and rapid health degradation (>2% loss in 90 days). Each alert fires at most once per 24 hours.

---

## Charge Control

Navigate to **Charge Control** in the sidebar.

**Charge Limit** — set your desired charge limit (20-100%). Managed policies may restrict the available range.

**Sailing Mode** — instead of hard-stopping at the limit, the battery floats in a range. For example, with limit=80% and spread=5%, charging stops at 80% and resumes at 75%. This reduces micro-charging cycles and SMC write frequency.

**Temporary Override** — need to charge to 100% for a trip? Click **2h**, **4h**, or **8h** to temporarily allow full charging. The limit automatically reverts when the timer expires. Persists across app restarts.

**Top Up** — charge to 100% until AC is unplugged (available from the popover).

**Recommended Mode** — one-click toggle that applies safe defaults:
- Charge limit: 80%
- Sailing mode: on (spread: 5%)
- Heat protection: on (threshold: 35C)
- Notifications: on

---

## Fan Control

Navigate to **Fans** in the sidebar. Fan control lets you take fan speed out of macOS's hands — useful for keeping a Mac quiet under light load or running fans harder before a sustained workload.

> **Requires the helper daemon (protocol v7+).** Fan writes happen as root in the helper, so the helper must be installed and up to date. If you upgraded from an older build, reinstall the helper when prompted (Settings → Helper Daemon → reinstall).

### Hardware support

| Hardware | Fan control |
|----------|-------------|
| Apple Silicon with fans (MacBook Pro, Mac mini, Mac Studio, iMac) | Supported |
| MacBook Air (Apple Silicon) | Fanless — the tab shows "No controllable fans" |
| Intel Macs | Not supported (sensors only) |

Capability detection runs at launch. On a Mac with no controllable fans the tab simply says so — that is expected, not an error.

### Modes

Pick a mode with the segmented control:

- **Auto** — macOS / the SMC firmware controls the fans. This is the default and safe state.
- **Manual** — hold every fan at a fixed RPM. Drag the slider (snaps to 50 RPM); the speed applies when you release. Speeds are clamped to each fan's reported min/max.
- **Curve** — fans follow a temperature → RPM curve, re-evaluated every second against the hottest aggregated sensor.

The overview card shows the aggregated temperature, each fan's actual and target RPM, and the active policy.

### Curve editor

In **Curve** mode you get an interactive editor:

- **Drag a point** to change its temperature (X) and RPM (Y). Points cannot cross their neighbours, so the curve stays monotonic in temperature.
- **Add point** / **Remove point** to change the curve's resolution (minimum two points).
- The dashed orange line marks the current aggregated temperature so you can see where you are on the curve.
- **Presets** → **Quiet** (stays near the floor until genuinely hot, then ramps) or **Full speed**.
- Click **Apply curve** to send it to the helper. Your custom curve is remembered between launches.

### Thermal safety guard

A safety guard runs continuously in the helper whenever fans are under manual or curve control. **It cannot be disabled.**

- If any sensor holds at/above the ceiling (base **100 °C**; Apple Silicon `Tp*` hot-spot sensors get a narrow allowance up to **110 °C**) for two consecutive checks, the guard forces fans back to system control and **latches** until temperatures fall ~5 °C below the ceiling.
- **Losing temperature visibility counts as unsafe:** if no sensor is readable while fans are under manual control, the guard immediately reverts to system control.
- When the guard trips, the Fans tab shows an orange banner with the reason, and it is recorded in the audit log (`fan_safety_guard`).

### Restoring system control

Aidente never leaves your fans stuck under manual control:

- Quitting the app restores system fan control (via the helper watchdog).
- If the helper crashes or is killed, it reconciles on next launch and restores system control if it finds leftover manual state.
- Switching back to **Auto** restores system control immediately.

---

## Power & Thermal

Navigate to **Power & Thermal** in the sidebar for a live view of how hard the machine is working and whether it's being throttled. Everything here is **read-only and needs no helper** — it works as soon as you launch the app.

It refreshes every two seconds and shows three cards:

- **Thermal pressure** — macOS's own assessment of thermal headroom (Nominal → Fair → Serious → Critical), color-coded. This is the cleanest "am I being throttled?" signal.
- **CPU speed** — the CPU speed limit as a percentage of full clock (from `pmset -g therm`), plus scheduler limit and available cores. 100% with no record means no throttling; below 100% means the CPU is being held back by heat or power limits. (On Apple Silicon `pmset` is the only public, non-root source for this.)
- **Power rails** — system power, adapter (DC-in) power, and input power in watts, plus input voltage and current, read directly from the SMC. Adapter and input rails read ~0 on battery because they measure charger delivery, not consumption.

---

## Safety

Navigate to **Safety** in the sidebar.

**Hard Floor** — minimum battery level (default 20%). Aidente will never drain below this.

**Heat Protection** — automatically pauses charging when battery temperature exceeds the threshold (configurable, 30-45C). Resumes when temperature drops 2C below threshold. Also triggers on macOS thermal states `.serious` and `.critical`.

---

## Alerts

Navigate to **Alerts** in the sidebar to set up rules that fire a macOS notification when the machine gets hot or starts throttling. Alerts run whenever the app is open and need **no helper** — every input is an unprivileged read.

### How rules work

Each rule watches one metric and fires when its condition holds long enough:

- **Thermal pressure** — fires when macOS thermal pressure reaches at least Fair / Serious / Critical.
- **CPU throttling** — fires when the CPU speed limit drops below a chosen percentage.
- **Battery temperature** — fires when battery temperature rises above a chosen °C.

Each rule has:

- **Enable** toggle.
- **Threshold** — the segment/slider specific to the metric.
- **Cooldown** — after firing, the rule stays quiet for this many minutes so you don't get spammed.
- **Notify when cleared** — optionally also send a notification when the condition resolves.

A short debounce means a rule only fires once the condition is *sustained*, not on a momentary spike. Aidente ships three sensible default rules (thermal pressure serious, CPU throttled below 80%, battery above 40 °C); add, edit, or delete rules freely.

### Recent alerts

The **Recent alerts** list shows the latest fired/resolved events with timestamps. The header also shows the current live readings (thermal pressure, CPU speed, battery temperature) so you can see how close you are to a threshold.

> Alerts post through the same notification channel as Smart Alerts, so make sure notifications are allowed for Aidente (Notifications settings).

---

## Schedule

Navigate to **Schedule** in the sidebar.

Create time-based charge schedules that automatically adjust the charge limit. Each schedule has a name, target limit, start/end time, and can be enabled/disabled independently.

---

## Calibration

Navigate to **Calibration** in the sidebar.

Runs a full charge-discharge-recharge cycle to recalibrate the battery gauge. Preconditions are enforced:
- AC adapter must be connected
- Battery temperature must be below 40C
- System thermal state must be nominal or fair
- Battery health must be above 70%
- Charge control must be enabled

If conditions become unsafe mid-calibration (AC disconnected, temperature spike, thermal pressure), calibration is automatically aborted and charging is reset. Progress is persisted to disk for crash recovery.

---

## Insights

Navigate to **Insights** in the sidebar.

Battery health trends based on daily data collection:

- **Health Trend** — 30-day and 90-day health deltas
- **Cycle Count** — cycles added in the last 30 days
- **Capacity History** — last 7 daily samples showing max/design capacity and health %
- **Degradation Estimate** — estimated monthly and yearly health loss based on observed data

Data is collected automatically (one sample per calendar day, kept for 365 days) and stored locally in `~/Library/Application Support/Aidente/battery-history.json`.

---

## Desktop Widgets

Aidente provides macOS desktop widgets (requires macOS 14 Sonoma+) for at-a-glance battery monitoring.

### Adding Widgets

1. Build a signed `Aidente.app` bundle.
2. Move `Aidente.app` into `/Applications`.
3. Launch `/Applications/Aidente.app` at least once so macOS can register the embedded widget extension.
4. Right-click the desktop and select **Edit Widgets** (or open Notification Center and click **Edit Widgets**).
5. Search for **"Aidente"** or **"Battery"**.
6. Drag a widget onto the desktop.
7. For **Battery Metric**, click **Edit Widget** to choose which metric to show.

### Available Widgets

**Battery Metric** (configurable) — pick any of 12 metrics from the widget editor:

| Metric | Small | Medium |
|--------|-------|--------|
| Battery Level | Gauge + percent + power source | Gauge + charge limit + time remaining |
| Battery Health | Health % + progress bar + delta | Health % + capacity + 30-day sparkline |
| Temperature | Temp value + condition label | Temp + condition + icon |
| Battery Cycles | Count + delta | Count + delta + 30-day sparkline |
| Time Remaining | Time to full/empty | Time + status label |
| Power Adapter | Watts + name | Watts + name + voltage/amperage |
| Power Consumption | System draw in watts | System draw + voltage/mA |
| Power Flow | Source/dest arrows + watts | Static Sankey diagram |
| Maximum Capacity | mAh + wear % | mAh + design capacity + sparkline |
| Charge Status | Status label + indicators | Status + control description + warnings |
| Last Calibration | Date + days ago | Date + days ago + recalibration warning |
| Battery Specs | Model + chip + age | Model + chip + manufactured + age |

**Legacy widgets** (static, no configuration):

- **Battery Status** (small) — gauge with health and temperature
- **Health Trend** (medium) — 30-day health sparkline with deltas
- **Battery Dashboard** (large) — full dashboard with sparklines and metrics

### Requirements for Widget Discovery

Widgets require the app to be **code-signed** for macOS to register the extension. Unsigned debug builds, raw binaries, or unlaunched app bundles will not appear in the widget gallery.

```bash
# Option 1: Build with a signing identity
./scripts/build.sh --release --sign "Apple Development: your@email.com"

# Move the signed app to /Applications and launch it once
cp -R .build/bundle/Aidente.app /Applications/
open /Applications/Aidente.app

# Option 2: Build and run from Xcode with automatic signing
# Then launch the built app once from DerivedData before opening Edit Widgets
```

To get a signing identity (free Apple ID is sufficient):
1. Open **Xcode** > **Settings** > **Accounts** > add your Apple ID
2. Xcode automatically creates a development signing certificate
3. Run `security find-identity -v -p codesigning` to see the identity name

After signing, launch the app bundle at least once. For the least friction with widget discovery, use `/Applications/Aidente.app`.

### Widget Data

Widgets refresh every 15 minutes and also update when battery state changes. The main app shares charge control state (limits, calibration, heat protection) with the widget via an App Group container (`group.com.aidente.app`). Battery readings and history are fetched directly by the widget extension.

---

## Siri Shortcuts Integration

Aidente provides App Intents for Apple Shortcuts:

- **Set Charge Limit** — "Set Aidente charge limit to 80%"
- **Get Battery State** — "Get battery status from Aidente"
- **Start Calibration** — "Start Aidente battery calibration"
- **Toggle Charging** — "Pause/resume charging via Aidente"

---

## Command Line (`aidente-cli`)

A companion CLI is built alongside the app (`swift build` produces `.build/debug/aidente-cli`). Most commands are **read-only and need no helper**; only fan/charge *changes* talk to the privileged daemon.

```bash
aidente-cli                      # battery status + hardware + SMC probe (default)
aidente-cli status               # same as above
aidente-cli power-flow           # AC / system / battery watts with an ASCII diagram
aidente-cli power                # thermal pressure, CPU throttle, SMC power rails
aidente-cli fans                 # fan status + temperatures (read-only)
aidente-cli fans auto            # return fans to system control      (needs helper)
aidente-cli fans manual 3000     # hold all fans at 3000 rpm           (needs helper)
aidente-cli fans curve quiet     # apply the Quiet preset curve        (needs helper)
aidente-cli fans curve full      # apply the Full-speed preset curve   (needs helper)
aidente-cli discharge --start    # force discharge on                  (needs helper)
aidente-cli discharge --stop     # force discharge off                 (needs helper)
aidente-cli discharge --to 60    # discharge down to 60%               (needs helper)
aidente-cli schedule list        # list charge schedules
aidente-cli schedule enable <name>
aidente-cli schedule disable <name>
aidente-cli help
```

Commands marked *(needs helper)* require the installed privileged daemon (the v7+ helper for fan commands); on a Mac with no controllable fans the `fans` commands report that and exit cleanly. The `power` and `fans` (status) commands are the quickest way to sanity-check telemetry and capability detection on a given machine without building the full app bundle.

---

## How Control Confidence Works

After every SMC write, Aidente reads the key back after 500ms to verify the value was accepted. If macOS or another process overrides the write:

1. Aidente retries once after another 500ms
2. If still overridden, confidence drops to **degraded** (yellow warning in popover)
3. Every 60 seconds, Aidente re-attempts verification to recover
4. After 10 minutes of degraded state, a notification is sent suggesting the user check macOS battery settings

This detects macOS Optimized Charging overrides, `powerd` heuristics, thermal throttling silently ignoring writes, and competing apps.

---

## Multi-Session Conflict

If another Aidente instance (or process) is actively controlling charging, a purple banner appears in the popover with a **Take Control** button. This prevents two sessions from fighting over SMC keys.

---

## Managed Policy (MDM)

Organizations can enforce charge limits via MDM configuration profiles. When a managed policy is active, a banner appears in the popover and certain settings may be locked or restricted.

---

## Data Storage

All data is stored locally. No network connections are ever made.

| File | Location | Purpose |
|------|----------|---------|
| Battery history | `~/Library/Group Containers/group.com.aidente.app/Aidente/battery-history.json` | Daily capacity/health/cycle samples (shared with widget) |
| Widget state | `~/Library/Group Containers/group.com.aidente.app/Aidente/widget-state.json` | Charge control state for widget display |
| Calibration state | `~/Library/Application Support/Aidente/calibration-state.json` | Crash recovery for in-progress calibration |
| Charge override | `~/Library/Application Support/Aidente/charge-override.json` | Temporary override expiry + previous limit |
| Schedules | `~/Library/Application Support/Aidente/schedules.json` | Saved charge schedules |
| Audit log | `~/Library/Logs/Aidente/audit.log` | Ring buffer of last 1000 SMC operations |
| User preferences | `~/Library/Preferences/` (UserDefaults) | All settings (charge limit, modes, toggles, fan mode/manual RPM/custom curve) |

> **Note:** Battery history and widget state use a shared App Group container so the widget extension can access them. Without App Group entitlements (e.g., unsigned builds), these fall back to `~/Library/Application Support/Aidente/`.

---

## Uninstalling

1. Open **Settings** in the sidebar
2. Click **Uninstall Helper & Reset** — this resets all charging keys, deletes audit logs, and unregisters the daemon
3. Quit Aidente
4. Delete `Aidente.app` from `/Applications`
5. Optionally remove `~/Library/Application Support/Aidente/` and UserDefaults
