import Foundation
import USBKit
import WattlyKit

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
    case "power":
        runPower()
    case "fans":
        runFans(args: Array(args.dropFirst(2)))
    case "discharge":
        runDischarge(args: Array(args.dropFirst(2)))
    case "schedule":
        runSchedule(args: Array(args.dropFirst(2)))
    case "connections":
        runConnections()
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
    Usage: wattly [command]

    Commands:
      status        Show battery status and diagnostics (default)
      power-flow    Show current power flow (AC/system/battery watts)
      power         Show power & thermal telemetry (pressure, CPU throttle, rails)
      fans          Fan status and control (Apple Silicon)
                      (no args)        Show fan status + temperatures
                      auto             Return fans to system control
                      manual <rpm>     Hold all fans at a fixed RPM
                      curve quiet|full Apply a preset curve
      discharge     Control force discharge
                      --start          Start discharging
                      --stop           Stop discharging
                      --to <percent>   Discharge to target percent
      schedule      Manage charge schedules
                      list             List all schedules
                      enable <name>    Enable a schedule by name
                      disable <name>   Disable a schedule by name
      connections   Show USB-C port/cable/charger/device tree details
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
        let probeKeys = ["BCLM", "BFCL", "CH0B", "CH0C", "CH0I", "CHTE", "CHIE", "CH0J", "CH0K", "CHWA", "ACLC", "B0St", "B0CT"]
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

// MARK: - Power & Thermal Telemetry

func runPower() {
    let smc: SMCClient
    do {
        smc = try SMCClient()
    } catch {
        print("Cannot open SMC: \(error.localizedDescription)")
        exit(1)
    }

    let snapshot = PowerReader(backend: smc).snapshot()

    printSection("Thermal")
    printRow("Thermal pressure:", snapshot.thermalPressure.rawValue)

    printSection("CPU")
    if snapshot.cpu.recorded {
        printRow("Speed limit:", "\(snapshot.cpu.speedLimitPercent ?? 100)%")
        if let scheduler = snapshot.cpu.schedulerLimitPercent {
            printRow("Scheduler limit:", "\(scheduler)%")
        }
        if let cpus = snapshot.cpu.availableCPUs {
            printRow("Available cores:", "\(cpus)")
        }
        printRow("Throttled:", snapshot.cpu.isThrottled ? "Yes" : "No")
    } else {
        printRow("Speed limit:", "100% (no throttling recorded)")
    }

    printSection("Power Rails")
    printRow("System (PSTR):", snapshot.systemPowerWatts.map { String(format: "%.1f W", $0) } ?? "(n/a)")
    printRow("Adapter (PDTR):", snapshot.packagePowerWatts.map { String(format: "%.1f W", $0) } ?? "(n/a)")
    printRow("Input:", snapshot.inputPowerWatts.map { String(format: "%.1f W", $0) } ?? "(n/a)")
    printRow("Input voltage (VD0R):", snapshot.inputVoltage.map { String(format: "%.2f V", $0) } ?? "(n/a)")
    printRow("Input current (ID0R):", snapshot.inputCurrent.map { String(format: "%.2f A", $0) } ?? "(n/a)")

    print("")
    print("Done. All reads are safe — no SMC writes were performed.")
    print("")
    exit(0)
}

// MARK: - Fans

func runFans(args: [String]) {
    let smc: SMCClient
    do {
        smc = try SMCClient()
    } catch {
        print("Cannot open SMC: \(error.localizedDescription)")
        exit(1)
    }

    let capabilities = FanCapabilityDetector().detect(using: smc)

    guard capabilities.hasControllableFans else {
        print("This Mac has no controllable fans (for example, a fanless MacBook Air).")
        exit(0)
    }

    // No args → status only (helper-free).
    guard let command = args.first else {
        let controller = FanController(backend: smc, capabilities: capabilities)
        printSection("Fans")
        for status in controller.status() {
            let actual = status.actualRPM.map { "\(Int($0)) rpm" } ?? "—"
            let target = status.targetRPM.map { "target \(Int($0))" } ?? "—"
            let mode = status.mode.map { "\($0)" } ?? "?"
            printRow("Fan \(status.index):", "\(actual) (\(target), mode \(mode))")
        }

        let samples = capabilities.temperatureKeys.compactMap { key -> (String, Double)? in
            guard let value = try? smc.readValue(key).decoded?.doubleValue, value > 1, value < 125 else { return nil }
            return (key, value)
        }
        if let hottest = samples.max(by: { $0.1 < $1.1 }) {
            printSection("Temperatures")
            printRow("Hottest sensor:", String(format: "%@ %.1f°C", hottest.0, hottest.1))
            printRow("Sensors read:", "\(samples.count)")
        }
        print("")
        print("Tip: 'wattly fans manual <rpm>' / 'fans auto' / 'fans curve quiet|full' (requires helper).")
        print("")
        exit(0)
    }

    // Mutating commands go through the privileged helper.
    let policy: FanControlPolicy
    switch command {
    case "auto":
        policy = .auto
    case "manual":
        guard args.count > 1, let rpm = Double(args[1]), rpm >= 0 else {
            print("Usage: wattly fans manual <rpm>")
            exit(1)
        }
        policy = .manual(rpm: rpm)
    case "curve":
        let maxRPM = FanController(backend: smc, capabilities: capabilities)
            .status().compactMap(\.maximumRPM).max() ?? 6000
        switch args.count > 1 ? args[1] : "" {
        case "quiet": policy = .curve(FanCurve.quiet(maxRPM: maxRPM))
        case "full": policy = .curve(FanCurve.full(maxRPM: maxRPM))
        default:
            print("Usage: wattly fans curve quiet|full")
            exit(1)
        }
    default:
        print("Unknown fans command: \(command)")
        print("Usage: wattly fans [auto | manual <rpm> | curve quiet|full]")
        exit(1)
    }

    let client = HelperClient()
    client.connect()
    guard client.isConnected else {
        print("Error: Cannot connect to helper daemon. Is the v7 helper installed?")
        exit(1)
    }

    Task {
        do {
            try await client.setFanPolicy(policy)
            print("Fan policy set: \(policy.label)")
        } catch {
            print("Error: \(error.localizedDescription)")
        }
        exit(0)
    }
}

// MARK: - Discharge

func runDischarge(args: [String]) {
    guard !args.isEmpty else {
        print("Usage: wattly discharge --start | --stop | --to <percent>")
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
                print("Discharge started. Use 'wattly discharge --stop' to stop.")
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
            print("Usage: wattly discharge --to <percent> (20-100)")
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
        print("Usage: wattly discharge --start | --stop | --to <percent>")
        exit(1)
    }
}

// MARK: - Schedule

func runSchedule(args: [String]) {
    guard !args.isEmpty else {
        print("Usage: wattly schedule list | enable <name> | disable <name>")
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
            print("Usage: wattly schedule \(args[0]) <name>")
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
        print("Usage: wattly schedule list | enable <name> | disable <name>")
        exit(1)
    }
}

// MARK: - Connections (USB-C feasibility harness)

func runConnections() {
    let scanner = USBConnectionScanner()
    let statuses = scanner.scan()

    printSection("USB-C Connections")

    guard !statuses.isEmpty else {
        print("Cable details unavailable on this Mac.")
        print("")
        exit(0)
    }

    for status in statuses {
        print("")
        print("  Port \(status.portNumber): \(status.name)")
        printRow("Status:", status.headline)

        if let cable = status.cable {
            let lines = CapabilitySummarizer.summarize(cable)
            if !lines.isEmpty {
                print("    Cable:")
                for line in lines {
                    print("      - \(line)")
                }
            }
        }

        if let charger = status.charger {
            print("    Charger:")
            if let watts = charger.systemReportedWatts {
                print("      Reported draw: \(watts) W")
            }
            if charger.profiles.isEmpty {
                print("      Profiles: (none reported)")
            } else {
                for (index, profile) in charger.profiles.enumerated() {
                    let volts = Double(profile.voltageMillivolts) / 1000.0
                    let amps = Double(profile.currentMilliamps) / 1000.0
                    let marker = index == charger.activeProfileIndex ? " (active)" : ""
                    print("      - \(formatVolts(volts))V \(formatAmps(amps))A (\(profile.watts)W)\(marker)")
                }
            }
        }

        if !status.diagnostics.isEmpty {
            print("    Diagnostics:")
            for diagnostic in status.diagnostics {
                print("      [\(diagnostic.severity)] \(diagnostic.title) — \(diagnostic.detail)")
            }
        }

        if !status.trustSignals.isEmpty {
            print("    Trust signals:")
            for signal in status.trustSignals {
                print("      [\(signal.severity)] \(signal.title) — \(signal.detail)")
            }
        }

        if !status.deviceTree.isEmpty {
            print("    Device tree:")
            printDeviceTree(status.deviceTree, indent: 6)
        }
    }

    print("")
    exit(0)
}

func printDeviceTree(_ devices: [ConnectedDevice], indent: Int) {
    let pad = String(repeating: " ", count: indent)
    for device in devices {
        var line = "\(pad)- \(device.name)"
        if let vendor = device.vendor { line += " (\(vendor))" }
        if let speed = device.negotiatedSpeed { line += " @ \(speed)" }
        print(line)
        if !device.children.isEmpty {
            printDeviceTree(device.children, indent: indent + 2)
        }
    }
}

private func formatVolts(_ volts: Double) -> String {
    volts.truncatingRemainder(dividingBy: 1) == 0
        ? String(format: "%.0f", volts)
        : String(format: "%.1f", volts)
}

private func formatAmps(_ amps: Double) -> String {
    amps.truncatingRemainder(dividingBy: 1) == 0
        ? String(format: "%.0f", amps)
        : String(format: "%.2f", amps)
}
