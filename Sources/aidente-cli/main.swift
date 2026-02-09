import Foundation
import AidenteKit

// MARK: - Helpers

func printSection(_ title: String) {
    print("")
    print("═══ \(title) ═══")
}

func printRow(_ label: String, _ value: String) {
    let padded = label.padding(toLength: 28, withPad: " ", startingAt: 0)
    print("  \(padded) \(value)")
}

// MARK: - Hardware Detection

printSection("Hardware Detection")

let detector = HardwareDetector()
let hardware = detector.detect()

printRow("Model:", hardware.modelIdentifier)
printRow("Chip Family:", hardware.chipFamily.rawValue)
printRow("Support Level:", hardware.support.rawValue)

let keys = hardware.smcKeys
if let k = keys.chargeLimitKey    { printRow("Charge Limit Key:", k) }
if let k = keys.inhibitChargingKey { printRow("Inhibit Charging Key:", k) }
if let k = keys.inhibitChargingFallbackKey { printRow("Inhibit Fallback Key:", k) }
if let k = keys.forceDischargeKey { printRow("Force Discharge Key:", k) }

// MARK: - Battery Status (IOKit)

printSection("Battery Status")

let reader = BatteryReader()
do {
    let status = try reader.readStatus()

    printRow("Charge:", "\(status.currentPercent)%")
    printRow("Max Capacity:", "\(status.maxCapacity) mAh")
    printRow("Design Capacity:", "\(status.designCapacity) mAh")
    printRow("Health:", String(format: "%.1f%%", status.healthPercent))
    printRow("Cycle Count:", "\(status.cycleCount)")
    printRow("Temperature:", String(format: "%.1f°C", status.temperature))
    printRow("Voltage:", String(format: "%.3f V", status.voltage))
    printRow("Amperage:", String(format: "%.0f mA", status.amperage))
    printRow("Charging:", status.isCharging ? "Yes" : "No")
    printRow("Power Source:", status.powerSourceDescription)

    if let ttf = status.timeToFull {
        printRow("Time to Full:", "\(ttf) min")
    }
    if let tte = status.timeToEmpty {
        printRow("Time to Empty:", "\(tte) min")
    }
} catch {
    print("  Error reading battery status: \(error.localizedDescription)")
}

// MARK: - SMC Key Probe

printSection("SMC Key Probe")

do {
    let smc = try SMCClient()

    if let count = try? smc.keyCount() {
        printRow("Total SMC Keys:", "\(count)")
    }

    // Probe battery-related keys
    let probeKeys = ["BCLM", "BFCL", "CH0B", "CH0C", "CH0I", "B0St", "B0CT"]
    for key in probeKeys {
        if let val = try? smc.readKey(key) {
            let hex = val.bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
            printRow("\(key) (\(val.dataType)):", hex)
        } else {
            printRow("\(key):", "(not readable)")
        }
    }
} catch {
    print("  Cannot open SMC: \(error.localizedDescription)")
    print("  (SMC access may require root or specific entitlements)")
}

// MARK: - Dry Run Simulation

printSection("Dry Run Simulation")

let dryRun = DryRunBatteryControlService(hardware: hardware)

print("  Simulating: set charge limit to 80%")
Task {
    do {
        try await dryRun.setChargeLimit(percent: 80)
        try await dryRun.setInhibitCharging(enabled: true)
        try await dryRun.resetToDefault()
    } catch {
        print("  Error: \(error.localizedDescription)")
    }

    // MARK: - IORegistry Dump (diagnostic)

    printSection("IORegistry Battery Properties (diagnostic)")

    let allProps = reader.allRegistryProperties()
    let interestingKeys = [
        "AppleRawCurrentCapacity", "AppleRawMaxCapacity",
        "DesignCapacity", "CycleCount", "Temperature",
        "VirtualTemperature", "Voltage", "InstantAmperage",
        "IsCharging", "ExternalConnected", "ManufactureDate",
        "BatteryInstalled", "PermanentFailureStatus",
        "Serial", "FirmwareSerialNumber",
    ]

    for key in interestingKeys {
        if let value = allProps[key] {
            printRow("\(key):", "\(value)")
        }
    }

    print("")
    print("Done. All reads are safe — no SMC writes were performed.")
    print("")

    exit(0)
}

// Keep run loop alive for async tasks
RunLoop.main.run()
