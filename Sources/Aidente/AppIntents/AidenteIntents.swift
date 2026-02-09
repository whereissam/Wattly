import AppIntents
import AidenteKit

// MARK: - Set Charge Limit

@available(macOS 14.0, *)
struct SetChargeLimitIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Charge Limit"
    static let description = IntentDescription("Set the Aidente battery charge limit percentage.")

    @Parameter(title: "Limit Percent", default: 80)
    var limitPercent: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Set charge limit to \(\.$limitPercent)%")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = AppViewModel.shared else {
            return .result(dialog: "Aidente is not running.")
        }

        let clamped = max(20, min(100, limitPercent))
        vm.updateChargeLimit(clamped)

        return .result(dialog: "Charge limit set to \(clamped)%.")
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
    static let description = IntentDescription("Set Aidente to charge to a target percent by a specific time.")

    @Parameter(title: "Target Percent", default: 100)
    var targetPercent: Int

    @Parameter(title: "Hour", default: 8)
    var hour: Int

    @Parameter(title: "Minute", default: 0)
    var minute: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Charge to \(\.$targetPercent)% by \(\.$hour):\(\.$minute)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let vm = AppViewModel.shared else {
            return .result(dialog: "Aidente is not running.")
        }

        let entry = ScheduleEntry(
            name: "Siri: Ready by \(hour):\(String(format: "%02d", minute))",
            mode: .readyBy,
            days: Set(Weekday.allCases),
            endTime: DateComponents(hour: max(0, min(23, hour)), minute: max(0, min(59, minute))),
            targetPercent: max(20, min(100, targetPercent)),
            outsidePercent: vm.chargeLimitPercent,
            isOneTime: true
        )
        vm.saveScheduleEntry(entry)

        return .result(dialog: "Schedule set: charge to \(targetPercent)% by \(hour):\(String(format: "%02d", minute)).")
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

// MARK: - App Shortcuts Provider

@available(macOS 14.0, *)
struct AidenteShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SetChargeLimitIntent(),
            phrases: [
                "Set \(.applicationName) charge limit to \(\.$limitPercent) percent"
            ],
            shortTitle: "Set Charge Limit",
            systemImageName: "battery.75percent"
        )

        AppShortcut(
            intent: GetBatteryStateIntent(),
            phrases: [
                "Get battery status from \(.applicationName)"
            ],
            shortTitle: "Battery Status",
            systemImageName: "battery.100percent"
        )

        AppShortcut(
            intent: TopUpIntent(),
            phrases: [
                "Top up battery with \(.applicationName)",
                "Charge to full until I unplug with \(.applicationName)"
            ],
            shortTitle: "Top Up Battery",
            systemImageName: "bolt.fill"
        )

        AppShortcut(
            intent: SetScheduleIntent(),
            phrases: [
                "Set \(.applicationName) to charge to \(\.$targetPercent) percent by \(\.$hour) \(\.$minute)"
            ],
            shortTitle: "Set Charge Schedule",
            systemImageName: "calendar.badge.clock"
        )
    }
}
