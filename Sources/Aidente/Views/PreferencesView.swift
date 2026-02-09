import SwiftUI
import ServiceManagement
import AidenteKit

/// Preferences window (opened via Settings link or Cmd+,).
struct PreferencesView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        TabView {
            GeneralTab(viewModel: viewModel)
                .tabItem { Label("General", systemImage: "gear") }

            SafetyTab(viewModel: viewModel)
                .tabItem { Label("Safety", systemImage: "shield.fill") }

            InsightsTab()
                .tabItem { Label("Insights", systemImage: "chart.line.uptrend.xyaxis") }

            AdvancedTab(viewModel: viewModel)
                .tabItem { Label("Advanced", systemImage: "wrench.and.screwdriver") }

            DiagnosticsTab(viewModel: viewModel)
                .tabItem { Label("Diagnostics", systemImage: "stethoscope") }

            AboutTab(viewModel: viewModel)
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 500, height: 520)
        .onAppear { viewModel.checkHelperStatus() }
    }
}

// MARK: - General

private struct GeneralTab: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        Form {
            Section("Recommended Battery Care") {
                Toggle(isOn: Binding(
                    get: { viewModel.recommendedModeEnabled },
                    set: { enabled in
                        if enabled {
                            viewModel.enableRecommendedMode()
                        } else {
                            viewModel.disableRecommendedMode()
                        }
                    }
                )) {
                    HStack {
                        Text("Recommended Battery Care")
                        if viewModel.recommendedModeEnabled {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundStyle(.green)
                                .font(.caption)
                        }
                    }
                }
                Text("Applies safe defaults: 80% limit, sailing mode, heat protection.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Charging") {
                HStack {
                    Text("Default Charge Limit")
                    Spacer()
                    Picker("", selection: $viewModel.chargeLimitPercent) {
                        ForEach(Array(stride(from: 20, through: 100, by: 5)), id: \.self) { val in
                            Text("\(val)%").tag(val)
                        }
                    }
                    .frame(width: 100)
                }
            }

            Section("Sailing Mode") {
                Toggle("Enable Sailing Mode", isOn: Binding(
                    get: { viewModel.sailingModeEnabled },
                    set: { viewModel.updateSailingMode($0) }
                ))
                Text("Let the battery float in a range instead of hard-stopping at the limit.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if viewModel.sailingModeEnabled {
                    HStack {
                        Text("Spread")
                        Spacer()
                        Picker("", selection: Binding(
                            get: { viewModel.sailingSpread },
                            set: { viewModel.updateSailingSpread($0) }
                        )) {
                            ForEach(Array(stride(from: 2, through: 15, by: 1)), id: \.self) { val in
                                Text("\(val)%").tag(val)
                            }
                        }
                        .frame(width: 100)
                    }
                    Text("Battery will float between \(max(viewModel.chargeLimitPercent - viewModel.sailingSpread, viewModel.hardFloor))% and \(viewModel.chargeLimitPercent)%.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Temporary Override") {
                if let override = viewModel.chargeOverride {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Charging to 100%")
                                .font(.subheadline.weight(.medium))
                            Text(override.remainingDescription)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Cancel") {
                            viewModel.cancelChargeOverride()
                        }
                        .font(.caption)
                    }
                } else {
                    HStack {
                        Text("Allow Full Charge For")
                        Spacer()
                        Button("2h") { viewModel.startChargeOverride(hours: 2) }
                        Button("4h") { viewModel.startChargeOverride(hours: 4) }
                        Button("8h") { viewModel.startChargeOverride(hours: 8) }
                    }
                    Text("Temporarily charges to 100%, then reverts to your limit.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Menu Bar") {
                Toggle("Show battery percentage", isOn: $viewModel.showPercentInMenuBar)
                Toggle("Show power (watts)", isOn: $viewModel.showWattsInMenuBar)

                HStack {
                    Text("Update Interval")
                    Spacer()
                    Picker("", selection: $viewModel.menuBarUpdateInterval) {
                        Text("1s").tag(1.0)
                        Text("5s").tag(5.0)
                        Text("15s").tag(15.0)
                        Text("30s").tag(30.0)
                    }
                    .frame(width: 100)
                }
            }

            Section("Startup") {
                Toggle("Launch at Login", isOn: Binding(
                    get: { SMAppService.mainApp.status == .enabled },
                    set: { enabled in
                        if enabled {
                            try? SMAppService.mainApp.register()
                        } else {
                            try? SMAppService.mainApp.unregister()
                        }
                    }
                ))
            }

            Section("Notifications") {
                Toggle("Enable notifications", isOn: $viewModel.notificationsEnabled)
                Text("Get notified when charge limits are reached, heat protection activates, and calibration progresses.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Smart battery alerts", isOn: $viewModel.smartAlertsEnabled)
                Text("Occasional alerts for high cycle count, low health, or elevated temperature.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
    }
}

// MARK: - Safety

private struct SafetyTab: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        Form {
            Section("Discharge Protection") {
                HStack {
                    Text("Hard Floor")
                    Spacer()
                    Picker("", selection: Binding(
                        get: { viewModel.hardFloor },
                        set: { viewModel.updateHardFloor($0) }
                    )) {
                        ForEach([10, 15, 20, 25, 30], id: \.self) { val in
                            Text("\(val)%").tag(val)
                        }
                    }
                    .frame(width: 100)
                }
                Text("Battery will never be drained below this level.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Heat Protection") {
                Toggle("Enable Heat Protection", isOn: Binding(
                    get: { viewModel.heatProtectionEnabled },
                    set: { viewModel.updateHeatProtection($0) }
                ))
                Text("Automatically pause charging when battery temperature is too high.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if viewModel.heatProtectionEnabled {
                    HStack {
                        Text("Temperature Threshold")
                        Spacer()
                        Picker("", selection: Binding(
                            get: { viewModel.heatThresholdCelsius },
                            set: { viewModel.updateHeatThreshold($0) }
                        )) {
                            ForEach(Array(stride(from: 30.0, through: 45.0, by: 1.0)), id: \.self) { val in
                                Text("\(Int(val))\u{00B0}C").tag(val)
                            }
                        }
                        .frame(width: 100)
                    }
                }
            }

            Section("On Quit") {
                Toggle("Reset charging to default when app quits", isOn: $viewModel.autoResetOnQuit)
            }
        }
        .formStyle(.grouped)
        .padding()
    }
}

// MARK: - Advanced

private struct AdvancedTab: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var showResetConfirmation = false

    var body: some View {
        Form {
            Section("Experimental Features") {
                Toggle("Enable charge control", isOn: $viewModel.experimentalEnabled)
                Text("Allows writing to SMC keys to control charging. Use at your own risk.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Battery Calibration") {
                CalibrationView(viewModel: viewModel)
            }

            Section("Charging Reset") {
                Button("Reset Charging to Default") {
                    showResetConfirmation = true
                }
                .disabled(!viewModel.helperInstalled)
                Text("Resets all SMC charging keys to factory defaults.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .confirmationDialog("Reset Charging?",
                                isPresented: $showResetConfirmation,
                                titleVisibility: .visible) {
                Button("Reset to Default", role: .destructive) {
                    viewModel.resetChargingToDefault()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will reset all charging controls (charge limit, inhibit, force discharge) to factory defaults.")
            }

            Section("Helper Daemon") {
                HStack {
                    Text("Status")
                    Spacer()
                    Text(viewModel.helperInstalled ? "Installed" : "Not Installed")
                        .foregroundStyle(viewModel.helperInstalled ? .green : .secondary)
                }

                if viewModel.helperInstalled {
                    Button("Uninstall Helper & Reset") {
                        viewModel.uninstallHelper()
                    }
                } else {
                    Button("Install Helper") {
                        viewModel.installHelper()
                    }

                    if let error = viewModel.helperInstallError {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 4) {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.red)
                                    .font(.caption)
                                Text("Install failed")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.red)
                            }
                            Text(error)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                            if Bundle.main.bundleIdentifier == nil {
                                Text("Tip: The helper requires a proper .app bundle. Run ./scripts/build.sh and launch from .build/bundle/Aidente.app")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
        .sheet(isPresented: $viewModel.showHelperInstallSheet) {
            HelperInstallSheet(viewModel: viewModel)
        }
    }
}

// MARK: - Helper Install Pre-flight Sheet

private struct HelperInstallSheet: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "gearshape.2.fill")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)

            Text("Install Background Helper")
                .font(.headline)

            VStack(alignment: .leading, spacing: 10) {
                Label {
                    Text("Aidente needs a background helper to communicate with battery hardware.")
                } icon: {
                    Image(systemName: "bolt.batteryblock.fill")
                        .foregroundStyle(.orange)
                }

                Label {
                    Text("macOS will show a \"Background Items Added\" notification — this is expected.")
                } icon: {
                    Image(systemName: "bell.badge.fill")
                        .foregroundStyle(.blue)
                }

                Label {
                    Text("You can remove it at any time from Settings \u{2192} Advanced \u{2192} Uninstall Helper.")
                } icon: {
                    Image(systemName: "trash.fill")
                        .foregroundStyle(.red)
                }
            }
            .font(.subheadline)

            Divider()

            HStack {
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Install Helper") {
                    viewModel.confirmInstallHelper()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 400)
    }
}

// MARK: - Diagnostics

private struct DiagnosticsTab: View {
    @ObservedObject var viewModel: AppViewModel

    enum DiagnosticsSection: String, CaseIterable {
        case auditLog = "Audit Log"
        case smcKeys = "SMC Keys"
    }

    @State private var selectedSection: DiagnosticsSection = .auditLog

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $selectedSection) {
                ForEach(DiagnosticsSection.allCases, id: \.self) { section in
                    Text(section.rawValue).tag(section)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.top, 12)
            .padding(.bottom, 8)

            switch selectedSection {
            case .auditLog:
                auditLogView
            case .smcKeys:
                smcKeysView
            }

            Divider()

            HStack {
                Button {
                    refresh()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }

                Spacer()

                Button("Export Diagnostics...") {
                    exportDiagnostics()
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .onAppear { refresh() }
    }

    private var auditLogView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if viewModel.auditLogEntries.isEmpty {
                        Text("No audit log entries.")
                            .foregroundStyle(.secondary)
                            .padding()
                    } else {
                        ForEach(Array(viewModel.auditLogEntries.enumerated()), id: \.offset) { index, entry in
                            Text(entry)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .id(index)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 4)
            }
            .onChange(of: viewModel.auditLogEntries.count) {
                if let last = viewModel.auditLogEntries.indices.last {
                    proxy.scrollTo(last, anchor: .bottom)
                }
            }
        }
    }

    private var smcKeysView: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                if viewModel.smcKeyValues.isEmpty {
                    Text("No SMC key values available.")
                        .foregroundStyle(.secondary)
                        .padding()
                } else {
                    ForEach(viewModel.smcKeyValues.keys.sorted(), id: \.self) { key in
                        HStack(alignment: .top) {
                            Text(key)
                                .font(.system(.caption, design: .monospaced))
                                .fontWeight(.semibold)
                                .frame(width: 50, alignment: .leading)
                            Text(viewModel.smcKeyValues[key] ?? "")
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 4)
        }
    }

    private func refresh() {
        guard viewModel.helperInstalled else { return }
        viewModel.fetchAuditLog()
        viewModel.fetchSMCKeyValues()
        viewModel.fetchHelperDiagnostics()
    }

    /// Known good default values per chip family for comparison.
    private static let knownGoodValues: [String: [String: String]] = [
        "Intel": [
            "BCLM": "64 (100 = no limit)",
        ],
        "Apple M1": [
            "CH0B": "00 (0x00 = charging enabled)",
            "CH0C": "00 (0x00 = charging enabled)",
            "CH0I": "00 (0x00 = discharge disabled)",
        ],
        "Apple M2": [
            "CH0B": "00 (0x00 = charging enabled)",
            "CH0C": "00 (0x00 = charging enabled)",
            "CH0I": "00 (0x00 = discharge disabled)",
        ],
        "Apple M3": [
            "CH0B": "00 (0x00 = charging enabled)",
            "CH0C": "00 (0x00 = charging enabled)",
            "CH0I": "00 (0x00 = discharge disabled)",
        ],
        "Apple M4": [
            "CH0B": "00 (0x00 = charging enabled)",
            "CH0C": "00 (0x00 = charging enabled)",
            "CH0I": "00 (0x00 = discharge disabled)",
        ],
    ]

    private static func thermalStateDescription(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        @unknown default: return "Unknown"
        }
    }

    private func exportDiagnostics() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "aidente-diagnostics.txt"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        var lines: [String] = []

        // Header
        lines.append("=== Aidente Diagnostics ===")
        lines.append("Generated: \(Date())")
        lines.append("")

        // Hardware
        lines.append("--- Hardware ---")
        if let hw = viewModel.hardwareInfo {
            lines.append("Model: \(hw.modelIdentifier)")
            lines.append("Chip: \(hw.chipFamily.rawValue)")
            lines.append("Support: \(hw.support.rawValue)")
            let keys = hw.smcKeys
            var smcKeyNames: [String] = []
            if let k = keys.chargeLimitKey { smcKeyNames.append("chargeLimit=\(k)") }
            if let k = keys.inhibitChargingKey { smcKeyNames.append("inhibit=\(k)") }
            if let k = keys.inhibitChargingFallbackKey { smcKeyNames.append("inhibitFallback=\(k)") }
            if let k = keys.forceDischargeKey { smcKeyNames.append("forceDischarge=\(k)") }
            lines.append("Detected SMC Keys: \(smcKeyNames.joined(separator: ", "))")
        }
        lines.append("")

        // System
        lines.append("--- System ---")
        lines.append("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("Thermal State: \(Self.thermalStateDescription(ProcessInfo.processInfo.thermalState))")
        lines.append("Helper Installed: \(viewModel.helperInstalled)")
        lines.append("Helper Version: \(viewModel.helperVersion)")
        lines.append("")

        // Helper Diagnostics
        lines.append("--- Helper Diagnostics ---")
        if viewModel.helperDiagnostics.isEmpty {
            lines.append("(unavailable)")
        } else {
            for key in viewModel.helperDiagnostics.keys.sorted() {
                lines.append("\(key): \(viewModel.helperDiagnostics[key] ?? "")")
            }
        }
        lines.append("")

        // Battery
        lines.append("--- Battery ---")
        if let status = viewModel.batteryStatus {
            lines.append("Level: \(status.currentPercent)%")
            lines.append("Health: \(String(format: "%.1f%%", status.healthPercent))")
            lines.append("Cycles: \(status.cycleCount)")
            lines.append("Temp: \(String(format: "%.1f°C", status.temperature))")
            lines.append("Voltage: \(String(format: "%.2fV", status.voltage))")
            lines.append("Amperage: \(String(format: "%.0f mA", status.amperage))")
            lines.append("Charging: \(status.isCharging)")
            lines.append("AC Connected: \(status.isACConnected)")
        } else {
            lines.append("(unavailable)")
        }
        lines.append("")

        // Charge Control
        lines.append("--- Charge Control ---")
        if let state = viewModel.controlState {
            lines.append("State: \(state.controllerState)")
            lines.append("Limit: \(state.limitPercent)%")
            lines.append("Inhibiting: \(state.isInhibiting)")
            lines.append("Sailing Mode: \(state.sailingModeEnabled)")
            lines.append("Heat Protection Active: \(state.isHeatProtectionActive)")
        } else {
            lines.append("(not active)")
        }
        lines.append("")

        // App Settings
        lines.append("--- Settings ---")
        lines.append("Charge Limit: \(viewModel.chargeLimitPercent)%")
        lines.append("Hard Floor: \(viewModel.hardFloor)%")
        lines.append("Experimental: \(viewModel.experimentalEnabled)")
        lines.append("Auto Reset on Quit: \(viewModel.autoResetOnQuit)")
        lines.append("Sailing Mode: \(viewModel.sailingModeEnabled) (spread: \(viewModel.sailingSpread)%)")
        lines.append("Heat Protection: \(viewModel.heatProtectionEnabled) (threshold: \(Int(viewModel.heatThresholdCelsius))°C)")
        lines.append("Notifications: \(viewModel.notificationsEnabled)")
        lines.append("")

        // SMC Keys with known-good comparison
        lines.append("--- SMC Key Values ---")
        if viewModel.smcKeyValues.isEmpty {
            lines.append("(none)")
        } else {
            let chipFamily = viewModel.hardwareInfo?.chipFamily.rawValue ?? ""
            let goodValues = Self.knownGoodValues[chipFamily] ?? [:]
            for key in viewModel.smcKeyValues.keys.sorted() {
                var line = "\(key): \(viewModel.smcKeyValues[key] ?? "")"
                if let good = goodValues[key] {
                    line += "  (default: \(good))"
                }
                lines.append(line)
            }
        }
        lines.append("")

        // Audit Log
        lines.append("--- Audit Log (last \(viewModel.auditLogEntries.count) entries) ---")
        if viewModel.auditLogEntries.isEmpty {
            lines.append("(empty)")
        } else {
            lines.append(contentsOf: viewModel.auditLogEntries)
        }

        try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }
}

// MARK: - About

private struct AboutTab: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "battery.100percent.circle.fill")
                .font(.system(size: 48))
                .foregroundStyle(.green)

            Text("Aidente")
                .font(.title2.weight(.semibold))

            Text("Battery charge limiter for macOS")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Divider()

            Grid(alignment: .leading, verticalSpacing: 6) {
                if let hw = viewModel.hardwareInfo {
                    GridRow {
                        Text("Hardware:").foregroundStyle(.secondary)
                        Text("\(hw.modelIdentifier) (\(hw.chipFamily.rawValue))")
                    }
                    GridRow {
                        Text("Support:").foregroundStyle(.secondary)
                        Text(hw.support.rawValue)
                            .foregroundStyle(hw.support == .full ? .green : .orange)
                    }
                }
                GridRow {
                    Text("Helper:").foregroundStyle(.secondary)
                    Text(viewModel.helperInstalled
                         ? viewModel.helperVersion
                         : "Not installed")
                }
            }
            .font(.subheadline)

            Spacer()
        }
        .padding()
    }
}
