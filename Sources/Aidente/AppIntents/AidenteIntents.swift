import AppIntents
import AidenteKit

// MARK: - Enums for App Shortcut phrases

@available(macOS 14.0, *)
enum ChargeLimitOption: Int, AppEnum {
    case p20 = 20, p40 = 40, p50 = 50, p60 = 60, p70 = 70
    case p75 = 75, p80 = 80, p85 = 85, p90 = 90, p95 = 95, p100 = 100

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Charge Limit Percent"
    static let caseDisplayRepresentations: [ChargeLimitOption: DisplayRepresentation] = [
        .p20: "20%", .p40: "40%", .p50: "50%", .p60: "60%", .p70: "70%",
        .p75: "75%", .p80: "80%", .p85: "85%", .p90: "90%", .p95: "95%", .p100: "100%",
    ]
}

@available(macOS 14.0, *)
enum ScheduleTimeOption: String, AppEnum {
    case sixAM = "6:00"
    case sevenAM = "7:00"
    case eightAM = "8:00"
    case nineAM = "9:00"
    case noon = "12:00"
    case sixPM = "18:00"
    case ninePM = "21:00"

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Schedule Time"
    static let caseDisplayRepresentations: [ScheduleTimeOption: DisplayRepresentation] = [
        .sixAM: "6 AM", .sevenAM: "7 AM", .eightAM: "8 AM", .nineAM: "9 AM",
        .noon: "noon", .sixPM: "6 PM", .ninePM: "9 PM",
    ]

    var hour: Int {
        switch self {
        case .sixAM: 6
        case .sevenAM: 7
        case .eightAM: 8
        case .nineAM: 9
        case .noon: 12
        case .sixPM: 18
        case .ninePM: 21
        }
    }
}

// MARK: - Set Charge Limit

@available(macOS 14.0, *)
struct SetChargeLimitIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Charge Limit"
    static let description = IntentDescription("Set the Aidente battery charge limit percentage.")

    @Parameter(title: "Limit Percent", default: .p80)
    var limitPercent: ChargeLimitOption

    static var parameterSummary: some ParameterSummary {
        Summary("Set charge limit to \(\.$limitPercent)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = AppViewModel.shared else {
            return .result(dialog: "Aidente is not running.")
        }

        let value = limitPercent.rawValue
        vm.updateChargeLimit(value)

        return .result(dialog: "Charge limit set to \(value)%.")
    }
}

// MARK: - Get Battery State

@available(macOS 14.0, *)
struct GetBatteryStateIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Battery Status"
    static let description = IntentDescription("Get current battery status from Aidente.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = AppViewModel.shared else {
            return .result(dialog: "Aidente is not running.")
        }

        guard let status = vm.batteryStatus else {
            return .result(dialog: "Battery status unavailable.")
        }

        let watts = status.voltage * abs(status.amperage) / 1000.0
        let temp = String(format: "%.1f", status.temperature)
        let health = String(format: "%.1f", status.healthPercent)

        let text = """
        Battery: \(status.currentPercent)%
        Health: \(health)%
        Charging: \(status.isCharging ? "Yes" : "No")
        Power: \(String(format: "%.1f", watts))W
        Temperature: \(temp)\u{00B0}C
        """

        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

// MARK: - Start Calibration

@available(macOS 14.0, *)
struct StartCalibrationIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Battery Calibration"
    static let description = IntentDescription("Start an automated battery calibration cycle.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = AppViewModel.shared else {
            return .result(dialog: "Aidente is not running.")
        }

        guard vm.canStartCalibration else {
            return .result(dialog: "Cannot start calibration. Ensure charge control is enabled and AC is connected.")
        }

        vm.startCalibration()
        return .result(dialog: "Battery calibration started. This will take several hours.")
    }
}

// MARK: - Top Up

@available(macOS 14.0, *)
struct TopUpIntent: AppIntent {
    static let title: LocalizedStringResource = "Top Up Battery"
    static let description = IntentDescription("Charge to 100% until you unplug, then revert to your normal limit.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = AppViewModel.shared else {
            return .result(dialog: "Aidente is not running.")
        }

        guard vm.chargeControlEnabled else {
            return .result(dialog: "Charge control is not enabled.")
        }

        vm.startTopUp()

        let percent = vm.batteryStatus?.currentPercent ?? 0
        var text = "Top up started at \(percent)%. Charging to 100%."
        if let ttf = vm.batteryStatus?.timeToFull, ttf > 0 {
            let h = ttf / 60
            let m = ttf % 60
            text += h > 0 ? " Estimated \(h)h \(m)m to full." : " Estimated \(m)m to full."
        }
        text += " Will revert to \(vm.chargeOverride?.previousLimit ?? vm.chargeLimitPercent)% when you unplug."

        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

// MARK: - Set Schedule

@available(macOS 14.0, *)
struct SetScheduleIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Charge Schedule"
    static let description = IntentDescription("Set Aidente to charge to 100% by a specific time.")

    @Parameter(title: "Ready By", default: .eightAM)
    var readyBy: ScheduleTimeOption

    static var parameterSummary: some ParameterSummary {
        Summary("Charge to 100% by \(\.$readyBy)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = AppViewModel.shared else {
            return .result(dialog: "Aidente is not running.")
        }

        let hour = readyBy.hour
        let entry = ScheduleEntry(
            name: "Siri: Ready by \(hour):00",
            mode: .readyBy,
            days: Set(Weekday.allCases),
            endTime: DateComponents(hour: hour, minute: 0),
            targetPercent: 100,
            outsidePercent: vm.chargeLimitPercent,
            isOneTime: true
        )
        vm.saveScheduleEntry(entry)

        return .result(dialog: "Schedule set: charge to 100% by \(hour):00.")
    }
}

// MARK: - Toggle Charging

@available(macOS 14.0, *)
struct ToggleChargingIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle Charge Control"
    static let description = IntentDescription("Enable or disable Aidente charge control.")

    @Parameter(title: "Enabled", default: true)
    var enabled: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Set charge control to \(\.$enabled)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = AppViewModel.shared else {
            return .result(dialog: "Aidente is not running.")
        }

        if enabled {
            vm.startChargeControl()
            return .result(dialog: "Charge control enabled.")
        } else {
            vm.stopChargeControl()
            return .result(dialog: "Charge control disabled.")
        }
    }
}

// MARK: - Set Sailing Mode

@available(macOS 14.0, *)
struct SetSailingModeIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Sailing Mode"
    static let description = IntentDescription("Enable or disable sailing mode with optional spread parameter.")

    @Parameter(title: "Enabled", default: true)
    var enabled: Bool

    @Parameter(title: "Spread Percent", default: 5)
    var spread: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Set sailing mode to \(\.$enabled) with \(\.$spread)% spread")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = AppViewModel.shared else {
            return .result(dialog: "Aidente is not running.")
        }

        vm.updateSailingMode(enabled)
        if enabled {
            vm.updateSailingSpread(max(2, min(15, spread)))
        }

        let msg: IntentDialog = enabled
            ? "Sailing mode enabled with \(max(2, min(15, spread)))% spread."
            : "Sailing mode disabled."
        return .result(dialog: msg)
    }
}

// MARK: - Set Heat Protection

@available(macOS 14.0, *)
struct SetHeatProtectionIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Heat Protection"
    static let description = IntentDescription("Enable or disable heat protection with optional temperature threshold.")

    @Parameter(title: "Enabled", default: true)
    var enabled: Bool

    @Parameter(title: "Threshold Celsius", default: 35)
    var threshold: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Set heat protection to \(\.$enabled) at \(\.$threshold)\u{00B0}C")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = AppViewModel.shared else {
            return .result(dialog: "Aidente is not running.")
        }

        vm.updateHeatProtection(enabled)
        if enabled {
            vm.updateHeatThreshold(Double(max(30, min(45, threshold))))
        }

        let msg: IntentDialog = enabled
            ? "Heat protection enabled at \(max(30, min(45, threshold)))\u{00B0}C."
            : "Heat protection disabled."
        return .result(dialog: msg)
    }
}

// MARK: - Get Power Flow

@available(macOS 14.0, *)
struct GetPowerFlowIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Power Flow"
    static let description = IntentDescription("Get current power flow data showing AC, system, and battery watts.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = AppViewModel.shared else {
            return .result(dialog: "Aidente is not running.")
        }

        guard let status = vm.batteryStatus else {
            return .result(dialog: "Battery status unavailable.")
        }

        let flow = PowerFlowData.from(status)
        let text = """
        Direction: \(flow.direction.rawValue)
        Adapter: \(String(format: "%.1f", flow.adapterWatts))W
        System: \(String(format: "%.1f", flow.systemWatts))W
        Battery: \(String(format: "%.1f", flow.batteryWatts))W
        """

        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

// MARK: - Set Discharge

@available(macOS 14.0, *)
struct SetDischargeIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Discharge"
    static let description = IntentDescription("Start or stop active discharge to the charge limit.")

    @Parameter(title: "Enabled", default: true)
    var enabled: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Set discharge to \(\.$enabled)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = AppViewModel.shared else {
            return .result(dialog: "Aidente is not running.")
        }

        guard vm.supportsDischarge else {
            return .result(dialog: "Force discharge is not supported on this hardware.")
        }

        vm.updateDischargeEnabled(enabled)

        let msg: IntentDialog = enabled
            ? "Discharge started to \(vm.chargeLimitPercent)%."
            : "Discharge stopped."
        return .result(dialog: msg)
    }
}

// MARK: - Get Health Report

@available(macOS 14.0, *)
struct GetHealthReportIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Health Report"
    static let description = IntentDescription("Get a detailed battery health report including capacity, cycles, and trends.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = AppViewModel.shared else {
            return .result(dialog: "Aidente is not running.")
        }

        guard let status = vm.batteryStatus else {
            return .result(dialog: "Battery status unavailable.")
        }

        let health = String(format: "%.1f", status.healthPercent)
        let temp = String(format: "%.1f", status.temperature)
        var text = """
        Health: \(health)%
        Capacity: \(status.maxCapacity) / \(status.designCapacity) mAh
        Cycle Count: \(status.cycleCount)
        Temperature: \(temp)\u{00B0}C
        """

        if let delta = BatteryHistory.shared.healthDelta(days: 30) {
            text += String(format: "\nHealth trend: %+.1f%% over 30 days", delta)
        }

        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

// MARK: - Set Schedule Active

@available(macOS 14.0, *)
struct SetScheduleActiveIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Schedule Active"
    static let description = IntentDescription("Enable or disable a named charge schedule.")

    @Parameter(title: "Schedule Name")
    var scheduleName: String

    @Parameter(title: "Enabled", default: true)
    var enabled: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Set schedule \(\.$scheduleName) to \(\.$enabled)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = AppViewModel.shared else {
            return .result(dialog: "Aidente is not running.")
        }

        guard let entry = vm.scheduleEntries.first(where: {
            $0.name.localizedCaseInsensitiveCompare(scheduleName) == .orderedSame
        }) else {
            let names = vm.scheduleEntries.map(\.name).joined(separator: ", ")
            let list = names.isEmpty ? "none" : names
            return .result(dialog: "Schedule '\(scheduleName)' not found. Available: \(list)")
        }

        vm.toggleScheduleEntry(entry.id, enabled: enabled)

        let msg: IntentDialog = enabled
            ? "Schedule '\(entry.name)' enabled."
            : "Schedule '\(entry.name)' disabled."
        return .result(dialog: msg)
    }
}

// MARK: - Mode Enum for App Intents

@available(macOS 14.0, *)
enum AidenteModeOption: String, AppEnum {
    case protect
    case travel
    case fullPower

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Battery Mode"
    static let caseDisplayRepresentations: [AidenteModeOption: DisplayRepresentation] = [
        .protect: "Protect",
        .travel: "Travel",
        .fullPower: "Full Power",
    ]

    var toAidenteMode: AidenteMode {
        switch self {
        case .protect: return .protect
        case .travel: return .travel
        case .fullPower: return .fullPower
        }
    }
}

// MARK: - Set Mode

@available(macOS 14.0, *)
struct SetModeIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Battery Mode"
    static let description = IntentDescription("Switch Aidente to a battery mode: Protect, Travel, or Full Power.")

    @Parameter(title: "Mode", default: .protect)
    var mode: AidenteModeOption

    static var parameterSummary: some ParameterSummary {
        Summary("Set battery mode to \(\.$mode)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = AppViewModel.shared else {
            return .result(dialog: "Aidente is not running.")
        }

        let aidenteMode = mode.toAidenteMode
        vm.setMode(aidenteMode)

        return .result(dialog: "Switched to \(aidenteMode.displayName) mode \u{2014} \(aidenteMode.subtitle).")
    }
}

// MARK: - Get Mode

@available(macOS 14.0, *)
struct GetModeIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Battery Mode"
    static let description = IntentDescription("Check what battery mode Aidente is currently in.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = AppViewModel.shared else {
            return .result(dialog: "Aidente is not running.")
        }

        let mode = vm.currentMode
        let text = "Aidente is in \(mode.displayName) mode \u{2014} \(mode.subtitle)."
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

// MARK: - Quick Action: Charge by Morning

@available(macOS 14.0, *)
struct ChargeByMorningIntent: AppIntent {
    static let title: LocalizedStringResource = "Charge by Morning"
    static let description = IntentDescription("Charge to 100% by tomorrow morning (8 AM), then revert to your normal limit.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = AppViewModel.shared else {
            return .result(dialog: "Aidente is not running.")
        }
        guard vm.chargeControlEnabled else {
            return .result(dialog: "Charge control is not enabled.")
        }
        vm.chargeByTomorrowMorning()
        return .result(dialog: "Scheduled: charge to 100% by 8:00 AM. Will revert to \(vm.chargeLimitPercent)% after.")
    }
}

// MARK: - Quick Action: Pause Tonight

@available(macOS 14.0, *)
struct PauseTonightIntent: AppIntent {
    static let title: LocalizedStringResource = "Pause Charging Tonight"
    static let description = IntentDescription("Pause charging until 6 AM tomorrow morning.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = AppViewModel.shared else {
            return .result(dialog: "Aidente is not running.")
        }
        guard vm.chargeControlEnabled else {
            return .result(dialog: "Charge control is not enabled.")
        }
        vm.pauseChargingTonight()
        return .result(dialog: "Charging paused until 6:00 AM.")
    }
}

// MARK: - Quick Action: Charge to Full Now

@available(macOS 14.0, *)
struct ChargeToFullNowIntent: AppIntent {
    static let title: LocalizedStringResource = "Charge to Full Now"
    static let description = IntentDescription("Charge to 100% now. Reverts to your normal limit when you unplug.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = AppViewModel.shared else {
            return .result(dialog: "Aidente is not running.")
        }
        guard vm.chargeControlEnabled else {
            return .result(dialog: "Charge control is not enabled.")
        }
        vm.chargeToFullNow()
        let percent = vm.batteryStatus?.currentPercent ?? 0
        return .result(dialog: "Charging to 100% from \(percent)%. Will revert to \(vm.chargeLimitPercent)% on unplug.")
    }
}

// MARK: - App Shortcuts Provider

@available(macOS 14.0, *)
struct AidenteShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        // Charging
        AppShortcut(
            intent: SetChargeLimitIntent(),
            phrases: [
                "Set \(.applicationName) charge limit to \(\.$limitPercent)"
            ],
            shortTitle: "Set Charge Limit",
            systemImageName: "battery.75percent"
        )

        AppShortcut(
            intent: ToggleChargingIntent(),
            phrases: [
                "Toggle charge control in \(.applicationName)",
                "Pause charging with \(.applicationName)"
            ],
            shortTitle: "Toggle Charge Control",
            systemImageName: "bolt.fill"
        )

        AppShortcut(
            intent: TopUpIntent(),
            phrases: [
                "Top up battery with \(.applicationName)",
                "Charge to full until I unplug with \(.applicationName)",
                "Prepare for travel with \(.applicationName)"
            ],
            shortTitle: "Top Up Battery",
            systemImageName: "bolt.fill"
        )

        AppShortcut(
            intent: SetDischargeIntent(),
            phrases: [
                "Start discharge in \(.applicationName)"
            ],
            shortTitle: "Set Discharge",
            systemImageName: "arrow.down.to.line"
        )

        // Protection
        AppShortcut(
            intent: SetSailingModeIntent(),
            phrases: [
                "Set sailing mode in \(.applicationName)",
                "Set \(.applicationName) sailing mode"
            ],
            shortTitle: "Sailing Mode",
            systemImageName: "wind"
        )

        AppShortcut(
            intent: SetHeatProtectionIntent(),
            phrases: [
                "Set heat protection in \(.applicationName)"
            ],
            shortTitle: "Heat Protection",
            systemImageName: "thermometer.sun.fill"
        )

        // Information
        AppShortcut(
            intent: GetBatteryStateIntent(),
            phrases: [
                "Get battery status from \(.applicationName)"
            ],
            shortTitle: "Battery Status",
            systemImageName: "battery.100percent"
        )

        AppShortcut(
            intent: GetPowerFlowIntent(),
            phrases: [
                "Get power flow from \(.applicationName)"
            ],
            shortTitle: "Power Flow",
            systemImageName: "arrow.left.arrow.right"
        )

        AppShortcut(
            intent: GetHealthReportIntent(),
            phrases: [
                "Get battery health from \(.applicationName)"
            ],
            shortTitle: "Health Report",
            systemImageName: "heart.fill"
        )

        // Modes
        AppShortcut(
            intent: SetModeIntent(),
            phrases: [
                "Set \(.applicationName) to \(\.$mode) mode",
                "Switch \(.applicationName) to \(\.$mode)"
            ],
            shortTitle: "Set Battery Mode",
            systemImageName: "switch.2"
        )

        AppShortcut(
            intent: GetModeIntent(),
            phrases: [
                "What mode is \(.applicationName) in"
            ],
            shortTitle: "Get Battery Mode",
            systemImageName: "questionmark.circle"
        )

        // Automation
        AppShortcut(
            intent: SetScheduleIntent(),
            phrases: [
                "Charge \(.applicationName) by \(\.$readyBy)"
            ],
            shortTitle: "Set Charge Schedule",
            systemImageName: "calendar.badge.clock"
        )

        // Quick Actions
        AppShortcut(
            intent: ChargeByMorningIntent(),
            phrases: [
                "Charge \(.applicationName) by morning",
                "Full battery by morning with \(.applicationName)",
                "Charge my Mac for tomorrow with \(.applicationName)"
            ],
            shortTitle: "Charge by Morning",
            systemImageName: "sunrise.fill"
        )

        AppShortcut(
            intent: PauseTonightIntent(),
            phrases: [
                "Don't charge tonight with \(.applicationName)",
                "Pause \(.applicationName) tonight",
                "Stop charging tonight with \(.applicationName)"
            ],
            shortTitle: "Pause Tonight",
            systemImageName: "moon.fill"
        )

        AppShortcut(
            intent: ChargeToFullNowIntent(),
            phrases: [
                "Charge \(.applicationName) to full now",
                "Full battery now with \(.applicationName)"
            ],
            shortTitle: "Charge to Full Now",
            systemImageName: "bolt.fill"
        )

    }
}
