import SwiftUI
import WattlyKit
import UniformTypeIdentifiers

/// Diagnostics view with audit log and SMC key viewer.
struct DiagnosticsView: View {
    @ObservedObject var viewModel: AppViewModel

    enum DiagnosticsSection: String, CaseIterable {
        case auditLog = "Audit Log"
        case smcKeys = "SMC Keys"
    }

    @State private var selectedSection: DiagnosticsSection = .auditLog

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Segmented picker card
                MetricCard(title: "Diagnostics", icon: Image(lucide: Lucide.activity), iconColor: .purple) {
                    VStack(spacing: 12) {
                        PillSegmentedPicker(
                            selection: $selectedSection,
                            options: DiagnosticsSection.allCases,
                            label: \.rawValue
                        )

                        switch selectedSection {
                        case .auditLog:
                            auditLogContent
                        case .smcKeys:
                            smcKeysContent
                        }

                        Divider()

                        HStack {
                            Button {
                                refresh()
                            } label: {
                                Label { Text("Refresh") } icon: { Image(lucide: Lucide.refreshCw) }
                            }
                            .buttonStyle(.capsuleSmall)

                            Spacer()

                            Button("Export Battery Data...") {
                                exportBatteryData()
                            }
                            .buttonStyle(.capsuleSmall)

                            Button("Export Diagnostics...") {
                                exportDiagnostics()
                            }
                            .buttonStyle(.capsuleSmall)
                        }
                    }
                }

                // Helper diagnostics card
                if !viewModel.helperDiagnostics.isEmpty {
                    helperDiagnosticsCard
                }
            }
            .padding(20)
        }
        .navigationTitle("Diagnostics")
        .onAppear { refresh() }
    }

    // MARK: - Audit Log

    private var auditLogContent: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if viewModel.auditLogEntries.isEmpty {
                        Text("No audit log entries.")
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 8)
                    } else {
                        ForEach(Array(viewModel.auditLogEntries.enumerated()), id: \.offset) { index, entry in
                            Text(entry)
                                .scaledFont(size: 10, design: .monospaced)
                                .textSelection(.enabled)
                                .id(index)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 300)
            .onChange(of: viewModel.auditLogEntries.count) {
                if let last = viewModel.auditLogEntries.indices.last {
                    proxy.scrollTo(last, anchor: .bottom)
                }
            }
        }
    }

    // MARK: - SMC Keys

    private var smcKeysContent: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                if viewModel.smcKeyValues.isEmpty {
                    Text("No SMC key values available.")
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    ForEach(viewModel.smcKeyValues.keys.sorted(), id: \.self) { key in
                        HStack(alignment: .top) {
                            Text(key)
                                .scaledFont(size: 10, design: .monospaced)
                                .fontWeight(.semibold)
                                .frame(width: 50, alignment: .leading)
                            Text(viewModel.smcKeyValues[key] ?? "")
                                .scaledFont(size: 10, design: .monospaced)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 300)
    }

    // MARK: - Helper Diagnostics

    private var helperDiagnosticsCard: some View {
        MetricCard(title: "Helper Info", icon: Image(systemName: "gearshape.2.fill"), iconColor: .orange) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(viewModel.helperDiagnostics.keys.sorted(), id: \.self) { key in
                    HStack(alignment: .top) {
                        Text(key)
                            .scaledFont(.caption, weight: .medium)
                            .frame(width: 120, alignment: .leading)
                        Text(viewModel.helperDiagnostics[key] ?? "")
                            .scaledFont(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
        }
    }

    private func refresh() {
        guard viewModel.helperInstalled else { return }
        viewModel.fetchAuditLog()
        viewModel.fetchSMCKeyValues()
        viewModel.fetchHelperDiagnostics()
    }

    private func exportBatteryData() {
        let exporter = BatteryDataExporter(
            batteryHistory: BatteryHistory.shared.allSamples,
            powerHistory: PowerHistory.shared.allSamples,
            stressScores: StressScoreEngine.shared.allScores(),
            chargeSessions: ChargeSessionLog.shared.allSessions,
            timeline: TimelineStore.shared.allEvents(),
            generatedAt: Date()
        )

        let panel = NSSavePanel()
        panel.nameFieldStringValue = exporter.suggestedFileName(for: .csv)
        panel.allowedContentTypes = [.commaSeparatedText, .json]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        // Pick format from the chosen file extension; default to CSV.
        let format: BatteryDataExporter.Format =
            url.pathExtension.lowercased() == "json" ? .json : .csv
        guard let data = try? exporter.export(as: format) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func exportDiagnostics() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "wattly-diagnostics.txt"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        var lines: [String] = []

        lines.append("=== Wattly Diagnostics ===")
        lines.append("Generated: \(Date())")
        lines.append("")

        lines.append("--- Hardware ---")
        if let hw = viewModel.hardwareInfo {
            lines.append("Model: \(hw.modelIdentifier)")
            lines.append("Chip: \(hw.chipName) (family: \(hw.chipFamily.rawValue))")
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

        lines.append("--- System ---")
        lines.append("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("Thermal State: \(thermalStateDescription(ProcessInfo.processInfo.thermalState))")
        lines.append("Helper Installed: \(viewModel.helperInstalled)")
        lines.append("Helper Version: \(viewModel.helperVersion)")
        lines.append("")

        lines.append("--- Helper Diagnostics ---")
        if viewModel.helperDiagnostics.isEmpty {
            lines.append("(unavailable)")
        } else {
            for key in viewModel.helperDiagnostics.keys.sorted() {
                lines.append("\(key): \(viewModel.helperDiagnostics[key] ?? "")")
            }
        }
        lines.append("")

        lines.append("--- Battery ---")
        if let status = viewModel.batteryStatus {
            lines.append("Level: \(status.currentPercent)%")
            lines.append("Health: \(String(format: "%.1f%%", status.healthPercent))")
            lines.append("Cycles: \(status.cycleCount)")
            lines.append("Temp: \(String(format: "%.1f\u{00B0}C", status.temperature))")
            lines.append("Voltage: \(String(format: "%.2fV", status.voltage))")
            lines.append("Amperage: \(String(format: "%.0f mA", status.amperage))")
            lines.append("Charging: \(status.isCharging)")
            lines.append("AC Connected: \(status.isACConnected)")
        } else {
            lines.append("(unavailable)")
        }
        lines.append("")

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

        lines.append("--- Settings ---")
        lines.append("Charge Limit: \(viewModel.chargeLimitPercent)%")
        lines.append("Hard Floor: \(viewModel.hardFloor)%")
        lines.append("Experimental: \(viewModel.experimentalEnabled)")
        lines.append("Auto Reset on Quit: \(viewModel.autoResetOnQuit)")
        lines.append("Sailing Mode: \(viewModel.sailingModeEnabled) (spread: \(viewModel.sailingSpread)%)")
        lines.append("Heat Protection: \(viewModel.heatProtectionEnabled) (threshold: \(Int(viewModel.heatThresholdCelsius))\u{00B0}C)")
        lines.append("Notifications: \(viewModel.notificationsEnabled)")
        lines.append("")

        lines.append("--- SMC Key Values ---")
        if viewModel.smcKeyValues.isEmpty {
            lines.append("(none)")
        } else {
            for key in viewModel.smcKeyValues.keys.sorted() {
                lines.append("\(key): \(viewModel.smcKeyValues[key] ?? "")")
            }
        }
        lines.append("")

        lines.append("--- Audit Log (last \(viewModel.auditLogEntries.count) entries) ---")
        if viewModel.auditLogEntries.isEmpty {
            lines.append("(empty)")
        } else {
            lines.append(contentsOf: viewModel.auditLogEntries)
        }

        try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    private func thermalStateDescription(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        @unknown default: return "Unknown"
        }
    }
}
