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

// MARK: - Subcommand Dispatch

let args = CommandLine.arguments

if args.count <= 1 || args[1] == "status" {
    runStatus()
} else {
    switch args[1] {
    case "power-flow":
        runPowerFlow()
    case "discharge":
        runDischarge(args: Array(args.dropFirst(2)))
    case "schedule":
        runSchedule(args: Array(args.dropFirst(2)))
    case "help", "--help", "-h":
        printUsage()
        exit(0)
    default:
        print("Unknown command: \(args[1])")
        printUsage()
        exit(1)
    }
}

RunLoop.main.run()

// MARK: - Usage

func printUsage() {
    print("""
    Usage: aidente-cli [command]

    Commands:
      status        Show battery status and diagnostics (default)
      power-flow    Show current power flow (AC/system/battery watts)
      discharge     Control force discharge
                      --start          Start discharging
                      --stop           Stop discharging
                      --to <percent>   Discharge to target percent
      schedule      Manage charge schedules
                      list             List all schedules
                      enable <name>    Enable a schedule by name
                      disable <name>   Disable a schedule by name
      help          Show this help message
    """)
}

// MARK: - Status (default)

func runStatus() {
    let detector = HardwareDetector()
    let hardware = detector.detect()

    printSection("Hardware Detection")
    printRow("Model:", hardware.modelIdentifier)
    printRow("Chip Family:", hardware.chipFamily.rawValue)
    printRow("Support Level:", hardware.support.rawValue)

    let keys = hardware.smcKeys
    if let k = keys.chargeLimitKey    { printRow("Charge Limit Key:", k) }
    if let k = keys.inhibitChargingKey { printRow("Inhibit Charging Key:", k) }
    if let k = keys.inhibitChargingFallbackKey { printRow("Inhibit Fallback Key:", k) }
    if let k = keys.forceDischargeKey { printRow("Force Discharge Key:", k) }
    if let k = keys.magSafeLEDKey     { printRow("MagSafe LED Key:", k) }

    printSection("Battery Status")
    let reader = BatteryReader()
    do {
        let status = try reader.readStatus()
        printRow("Charge:", "\(status.currentPercent)%")
        if let raw = status.rawPercent {
            printRow("Hardware Percent:", "\(raw)%")
        }
        printRow("Max Capacity:", "\(status.maxCapacity) mAh")
        printRow("Design Capacity:", "\(status.designCapacity) mAh")
        printRow("Health:", String(format: "%.1f%%", status.healthPercent))
        printRow("Cycle Count:", "\(status.cycleCount)")
        printRow("Temperature:", String(format: "%.1f°C", status.temperature))
        printRow("Voltage:", String(format: "%.3f V", status.voltage))
        printRow("Amperage:", String(format: "%.0f mA", status.amperage))
        printRow("Charging:", status.isCharging ? "Yes" : "No")
        printRow("Power Source:", status.powerSourceDescription)

        let watts = status.voltage * abs(status.amperage) / 1000.0
        printRow("Power:", String(format: "%.1f W", watts))

        if let ttf = status.timeToFull {
            printRow("Time to Full:", "\(ttf) min")
        }
        if let tte = status.timeToEmpty {
            printRow("Time to Empty:", "\(tte) min")
        }
    } catch {
        print("  Error reading battery status: \(error.localizedDescription)")
    }

    printSection("SMC Key Probe")
    do {
        let smc = try SMCClient()
        if let count = try? smc.keyCount() {
            printRow("Total SMC Keys:", "\(count)")
        }
        let probeKeys = ["BCLM", "BFCL", "CH0B", "CH0C", "CH0I", "ACLC", "B0St", "B0CT"]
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

    // Managed policy
    let policy = ManagedPolicy.load()
    if policy.isManaged {
        printSection("Managed Policy")
        if let max = policy.maxChargeLimit { printRow("Max Charge Limit:", "\(max)%") }
        if let min = policy.minChargeLimit { printRow("Min Charge Limit:", "\(min)%") }
        if policy.disableCalibration { printRow("Calibration:", "Disabled by policy") }
        if policy.disableDischarge { printRow("Discharge:", "Disabled by policy") }
    }

    print("")
    print("Done. All reads are safe — no SMC writes were performed.")
    print("")
    exit(0)
}

// MARK: - Power Flow

func runPowerFlow() {
    let reader = BatteryReader()
    do {
        let status = try reader.readStatus()
        let flow = PowerFlowData.from(status)

        printSection("Power Flow")
        printRow("Direction:", flow.direction.rawValue)
        printRow("Adapter:", String(format: "%.1f W", flow.adapterWatts))
        printRow("System:", String(format: "%.1f W", flow.systemWatts))
        printRow("Battery:", String(format: "%.1f W", flow.batteryWatts))

        // ASCII flow diagram
        print("")
        switch flow.direction {
        case .charging:
            print("  [AC ⚡] ──→ [System 💻] ──→ [Battery 🔋]")
        case .discharging:
            print("  [AC ⚡]     [System 💻] ←── [Battery 🔋]")
        case .idle:
            print("  [AC ⚡] ··· [System 💻] ··· [Battery 🔋]")
        case .supplementing:
            print("  [AC ⚡] ──→ [System 💻] ←── [Battery 🔋]")
        }
    } catch {
        print("Error: \(error.localizedDescription)")
    }
    print("")
    exit(0)
}

// MARK: - Discharge

func runDischarge(args: [String]) {
    guard !args.isEmpty else {
        print("Usage: aidente-cli discharge --start | --stop | --to <percent>")
        exit(1)
    }

    let client = HelperClient()
    client.connect()
    guard client.isConnected else {
        print("Error: Cannot connect to helper daemon. Is it installed?")
        exit(1)
    }

    let reader = BatteryReader()

    switch args[0] {
    case "--start":
        Task {
            do {
                try await client.setInhibitCharging(enabled: true)
                try await client.setForceDischarge(enabled: true)
                print("Discharge started. Use 'aidente-cli discharge --stop' to stop.")
            } catch {
                print("Error: \(error.localizedDescription)")
            }
            exit(0)
        }

    case "--stop":
        Task {
            do {
                try await client.setForceDischarge(enabled: false)
                try await client.setInhibitCharging(enabled: false)
                print("Discharge stopped.")
            } catch {
                print("Error: \(error.localizedDescription)")
            }
            exit(0)
        }

    case "--to":
        guard args.count > 1, let target = Int(args[1]), (20...100).contains(target) else {
            print("Usage: aidente-cli discharge --to <percent> (20-100)")
            exit(1)
        }

        Task {
            do {
                let initial = try reader.readStatus()
                guard initial.currentPercent > target else {
                    print("Battery already at \(initial.currentPercent)% (target: \(target)%). Nothing to do.")
                    exit(0)
                }

                try await client.setInhibitCharging(enabled: true)
                try await client.setForceDischarge(enabled: true)
                print("Discharging from \(initial.currentPercent)% to \(target)%...")

                while true {
                    let status = try reader.readStatus()
                    print("\r  Battery: \(status.currentPercent)% → \(target)%", terminator: "")
                    fflush(stdout)

                    if status.currentPercent <= target {
                        try await client.setForceDischarge(enabled: false)
                        try await client.setInhibitCharging(enabled: false)
                        print("\n  Done! Battery at \(status.currentPercent)%.")
                        break
                    }

                    try await Task.sleep(nanoseconds: 5_000_000_000)
                }
            } catch {
                print("\nError: \(error.localizedDescription)")
                // Try to stop discharge on error
                try? await client.setForceDischarge(enabled: false)
                try? await client.setInhibitCharging(enabled: false)
            }
            exit(0)
        }

    default:
        print("Unknown discharge option: \(args[0])")
        print("Usage: aidente-cli discharge --start | --stop | --to <percent>")
        exit(1)
    }
}

// MARK: - Schedule

func runSchedule(args: [String]) {
    guard !args.isEmpty else {
        print("Usage: aidente-cli schedule list | enable <name> | disable <name>")
        exit(1)
    }

    switch args[0] {
    case "list":
        let entries = ScheduleEntry.loadAll()
        if entries.isEmpty {
            print("No schedules configured.")
        } else {
            printSection("Charge Schedules")
            for entry in entries {
                let status = entry.enabled ? "✓" : "✗"
                let mode = entry.mode == .readyBy
                    ? "Ready by \(ScheduleEntry.formatTime(entry.endTime))"
                    : "\(ScheduleEntry.formatTime(entry.startTime))–\(ScheduleEntry.formatTime(entry.endTime))"
                let days = Weekday.allCases
                    .filter { entry.days.contains($0) }
                    .map(\.initial)
                    .joined()
                printRow("[\(status)] \(entry.name):", "\(mode) → \(entry.targetPercent)% [\(days)]")
            }
        }
        print("")
        exit(0)

    case "enable", "disable":
        let enabled = args[0] == "enable"
        guard args.count > 1 else {
            print("Usage: aidente-cli schedule \(args[0]) <name>")
            exit(1)
        }
        let name = args.dropFirst().joined(separator: " ")
        var entries = ScheduleEntry.loadAll()
        guard let index = entries.firstIndex(where: {
            $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
        }) else {
            let names = entries.map(\.name).joined(separator: ", ")
            print("Schedule '\(name)' not found. Available: \(names.isEmpty ? "none" : names)")
            exit(1)
        }
        entries[index].enabled = enabled
        ScheduleEntry.saveAll(entries)
        print("Schedule '\(entries[index].name)' \(enabled ? "enabled" : "disabled").")
        exit(0)

    default:
        print("Unknown schedule command: \(args[0])")
        print("Usage: aidente-cli schedule list | enable <name> | disable <name>")
        exit(1)
    }
}
