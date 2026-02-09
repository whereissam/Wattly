# Usage Guide

## Building from Source

### Requirements

- macOS 14 (Sonoma) or later
- Xcode 15+ or Swift 6.0+ toolchain
- An Intel (2016+) or Apple Silicon Mac

### Build

```bash
# Debug build
swift build

# Release build + app bundle + DMG
./scripts/build.sh --release

# Release build with code signing
./scripts/build.sh --release --sign "Developer ID Application: ..."

# Release + sign + notarize
./scripts/build.sh --release --sign "..." --notarize
```

The build script produces `Aidente.app` in the `build/` directory and optionally a `.dmg` installer.

### Run (development)

The quickest way to test during development — run the binary directly:

```bash
swift build
.build/debug/Aidente
```

### Install (release)

1. Run `./scripts/build.sh` to create the `.app` bundle in `.build/bundle/`.
2. Drag `Aidente.app` into `/Applications`.
3. Launch Aidente.

> **Important:** Aidente is a **menu bar-only app**. It does **not** show a Dock icon or open a window. After launching, look for a **small battery icon in the menu bar** (top-right of your screen, near Wi-Fi and clock icons). If you don't see it, it may be hidden behind the notch on newer MacBooks — try holding Cmd and dragging other menu bar icons to make room.

### First launch

1. **Click the battery icon** in the menu bar to open the popover.
2. Click the **gear icon** ("Settings") at the bottom of the popover, or press **Cmd+,**.
3. Go to **Advanced** tab and click **Install Helper** to install the privileged background daemon. macOS will show a "Background Items Added" notification — this is expected.

---

## Getting Started

### Menu Bar Popover

Click the Aidente icon in the menu bar to see:

- **Battery percentage** (large display)
- **Power source** (AC / Battery) and charging state
- **Health ring** — visual indicator of battery health, with a 30-day trend delta
- **Charge limit slider** — drag to set your desired limit (requires Experimental mode)
- **Pause Charging toggle** — enable/disable active charge control
- **Control status** — shows current state (e.g., "Limit set to 80%", "Sailing at 80%")
- **Control confidence** — if macOS overrides your settings, a yellow warning appears

Bottom bar:
- **Stats** — detailed battery statistics (health, cycles, temperature, electrical data)
- **Settings** — opens the preferences window
- **Quit** — exits the app (resets charging to default if configured)

---

## Settings

Open Settings via the menu bar popover or `Cmd+,`.

### General Tab

**Recommended Battery Care** — One-click toggle that applies safe defaults:
- Charge limit: 80%
- Sailing mode: on (spread: 5%)
- Heat protection: on (threshold: 35C)
- Notifications: on

This is the best starting point for most users.

**Charging** — Set a custom default charge limit (20–100%).

**Sailing Mode** — Instead of hard-stopping at the limit, the battery floats in a range. For example, with limit=80% and spread=5%, charging stops at 80% and resumes at 75%. This reduces micro-charging cycles and SMC write frequency.

**Temporary Override** — Need to charge to 100% for a trip? Click **2h**, **4h**, or **8h** to temporarily allow full charging. The limit automatically reverts when the time expires. Persists across app restarts.

**Menu Bar** — Customize what's shown in the menu bar:
- Battery percentage
- Power draw in watts
- Update interval (1s / 5s / 15s / 30s)

**Startup** — Toggle Launch at Login.

**Notifications** — Enable/disable charge limit, heat protection, and calibration notifications.

**Smart Battery Alerts** — Opt-in contextual alerts for:
- High cycle count (>900)
- Low health (<80%)
- Elevated temperature while not charging (>40C)
- Rapid health degradation (>2% loss in 90 days)

Each alert fires at most once per 24 hours.

### Safety Tab

**Hard Floor** — Minimum battery level (default 20%). Aidente will never drain below this.

**Heat Protection** — Automatically pauses charging when battery temperature exceeds the threshold (configurable, 30–45C). Resumes when temperature drops 2C below the threshold. Also triggers on macOS thermal states `.serious` and `.critical`.

**On Quit** — Reset charging to default when the app exits (recommended, on by default).

### Insights Tab

Battery health trends based on daily data collection:

- **Health Trend** — 30-day and 90-day health deltas
- **Cycle Count** — cycles added in the last 30 days
- **Capacity History** — last 7 daily samples showing max/design capacity and health %
- **Degradation Estimate** — estimated monthly and yearly health loss based on observed data

Data is collected automatically (one sample per calendar day, kept for 365 days) and stored locally in `~/Library/Application Support/Aidente/battery-history.json`.

### Advanced Tab

**Experimental Features** — Must be enabled before charge control works. This is a safety gate to ensure users consciously opt in to SMC writes.

**Battery Calibration** — Runs a full charge-discharge-recharge cycle to recalibrate the battery gauge. Preconditions are enforced before starting:
- AC adapter must be connected
- Battery temperature must be below 40C
- System thermal state must be nominal or fair
- Battery health must be above 70%

If conditions become unsafe mid-calibration (AC disconnected, temperature spike, thermal pressure), calibration is automatically aborted and charging is reset.

**Charging Reset** — Resets all SMC charging keys to factory defaults.

**Helper Daemon** — Install or uninstall the privileged background helper. The helper is required for all charge control features. Uninstalling resets all charging keys and deletes audit logs.

### Diagnostics Tab

- **Audit Log** — every SMC write logged with timestamp, key, old/new values
- **SMC Keys** — current values of all detected SMC keys
- **Export Diagnostics** — generates a comprehensive text file for troubleshooting

### About Tab

Shows hardware model, chip family, support level, and helper version.

---

## Siri Shortcuts Integration

Aidente provides App Intents for Apple Shortcuts:

- **Set Charge Limit** — "Set Aidente charge limit to 80%"
- **Get Battery State** — "Get battery status from Aidente"
- **Start Calibration** — "Start Aidente battery calibration"
- **Toggle Charging** — "Pause/resume charging via Aidente"

---

## How Control Confidence Works

After every SMC write, Aidente reads the key back after 500ms to verify the value was accepted. If macOS or another process overrides the write:

1. Aidente retries once after another 500ms
2. If still overridden, confidence drops to **degraded** (yellow warning in popover)
3. Every 60 seconds, Aidente re-attempts verification to recover
4. After 10 minutes of degraded state, a notification is sent suggesting the user check macOS battery settings

This detects macOS Optimized Charging overrides, `powerd` heuristics, thermal throttling silently ignoring writes, and competing apps.

---

## How Temporary Override Works

When you need a full charge (e.g., before a flight):

1. Go to **Settings > General > Temporary Override**
2. Click **2h**, **4h**, or **8h**
3. The charge limit is set to 100% temporarily
4. A countdown is shown in Settings
5. When the timer expires, the previous limit is restored automatically
6. If the app restarts during an override, the persisted expiry is checked and the override continues or reverts as appropriate

---

## Data Storage

All data is stored locally. No network connections are ever made.

| File | Location | Purpose |
|------|----------|---------|
| Battery history | `~/Library/Application Support/Aidente/battery-history.json` | Daily capacity/health/cycle samples |
| Calibration state | `~/Library/Application Support/Aidente/calibration-state.json` | Crash recovery for in-progress calibration |
| Charge override | `~/Library/Application Support/Aidente/charge-override.json` | Temporary override expiry + previous limit |
| Audit log | `~/Library/Logs/Aidente/audit.log` | Ring buffer of last 1000 SMC operations |
| User preferences | `~/Library/Preferences/` (UserDefaults) | All settings (charge limit, modes, toggles) |

---

## Uninstalling

1. Open **Settings > Advanced > Helper Daemon**
2. Click **Uninstall Helper & Reset** — this resets all charging keys, deletes audit logs, and unregisters the daemon
3. Quit Aidente
4. Delete `Aidente.app` from `/Applications`
5. Optionally remove `~/Library/Application Support/Aidente/` and UserDefaults
