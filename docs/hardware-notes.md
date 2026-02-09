# Hardware Notes

Per-model SMC key findings and IOKit reference. Update as testing proceeds.

## SMC Key Reference

### Intel Macs (2016+)

| Key    | Type | Values    | Purpose                          |
|--------|------|-----------|----------------------------------|
| `BCLM` | ui8  | 20-100    | Battery Charge Level Max (hw)    |
| `BFCL` | ui8  | 0-100     | Battery Final Charge Level (LED) |

* Write `BCLM=77` to display ~80% max (3% overshoot typical).
* Hardware-enforced — persists across sleep/reboot.

### Apple Silicon (M1/M2/M3/M4)

| Key    | Type | Values       | Purpose                                    |
|--------|------|--------------|--------------------------------------------|
| `CH0B` | byte | `00`/`01`+   | Enable/disable charging (legacy, less reliable) |
| `CH0C` | byte | `00`/`01`+   | Enable/disable charging (preferred, fw >= 13.0) |
| `CH0I` | byte | `00`/`01`    | Force discharge (`01`) / normal (`00`)     |

* Software-enforced only — must actively maintain.
* Firmware reliably supports 80% and 100% thresholds; other values require active toggle.
* `CH0B` may trigger charging during sleep; prefer `CH0C`.
* `CH0I` force-discharge: always enforce a hard floor (never drain below 20%).

### SMC Data Types

| Type   | Description                          |
|--------|--------------------------------------|
| `ui8`  | Unsigned 8-bit integer (0-255)       |
| `ui16` | Unsigned 16-bit integer              |
| `si8`  | Signed 8-bit integer                 |
| `flt`  | 32-bit IEEE float                    |
| `flag` | Boolean (1 byte)                     |

## IOKit Battery Properties (IORegistry)

Access via: `IOService:/AppleACPIPlatformExpert/SMB0/AppleECSMBusController/AppleSmartBatteryManager/AppleSmartBattery`

| Property                 | Type      | Notes                                |
|--------------------------|-----------|--------------------------------------|
| `CurrentCapacity`        | CFNumber  | Current charge (mAh or %)            |
| `MaxCapacity`            | CFNumber  | Current max capacity (mAh)           |
| `DesignCapacity`         | CFNumber  | Original design capacity (mAh)       |
| `AppleRawCurrentCapacity`| CFNumber  | Raw mAh (more accurate)              |
| `AppleRawMaxCapacity`    | CFNumber  | Raw max mAh                          |
| `CycleCount`             | CFNumber  | Battery cycle count                  |
| `Temperature`            | CFNumber  | Centidegrees Celsius (divide by 100) |
| `VirtualTemperature`     | CFNumber  | Virtual sensor reading               |
| `Voltage`                | CFNumber  | Current voltage (mV)                 |
| `InstantAmperage`        | CFNumber  | Current draw (mA, signed)            |
| `IsCharging`             | CFBoolean | Charging state                       |
| `ExternalConnected`      | CFBoolean | AC adapter connected                 |
| `ManufactureDate`        | CFNumber  | 16-bit: day(0-4) month(5-8) year(9-15, +1980) |

## Known Issues

### macOS 15.5+ / M4 (Tahoe firmware)

* SMC firmware updates ("Tahoe 26") can silently break charge limiting.
* Firmware persists across OS downgrades — cannot revert.
* Symptoms: charge limits ignored, battery charges to 100%, charger disconnects/reconnects on lock screen.
* Affected: M2, M3, M4 MacBooks.

### Apple Silicon Sleep Behavior

* Cannot control charging when MacBook is shut down (always charges to 100%).
* Limited control during sleep — `CH0B` may reset; `CH0C` is more reliable.
* Charge limit may be exceeded during OS updates (daemon process killed).

## Reference Projects

* [bclm](https://github.com/zackelia/bclm) — Intel BCLM wrapper (Swift)
* [battery](https://github.com/actuallymentor/battery) — CLI/GUI for Apple Silicon (shell + Swift)
* [batt](https://github.com/charlie0129/batt) — Go-based daemon for Apple Silicon
* [AlDente](https://github.com/AppHouseKitchen/AlDente-Charge-Limiter) — open-source battery limiter
* [VirtualSMC SMCKeys.txt](https://github.com/acidanthera/VirtualSMC/blob/master/Docs/SMCKeys.txt) — comprehensive SMC key docs

> [!CAUTION]
> Writing the wrong value to an unknown SMC key can interfere with fan control, thermal throttling, or damage hardware. Only write to documented keys from verified open-source projects.
