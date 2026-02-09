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

            AdvancedTab(viewModel: viewModel)
                .tabItem { Label("Advanced", systemImage: "wrench.and.screwdriver") }

            AboutTab(viewModel: viewModel)
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 450, height: 300)
        .onAppear { viewModel.checkHelperStatus() }
    }
}

// MARK: - General

private struct GeneralTab: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        Form {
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

    var body: some View {
        Form {
            Section("Experimental Features") {
                Toggle("Enable charge control", isOn: $viewModel.experimentalEnabled)
                Text("Allows writing to SMC keys to control charging. Use at your own risk.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
                }
            }

            Section("Diagnostics") {
                Button("Export Diagnostics...") {
                    exportDiagnostics()
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private func exportDiagnostics() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "aidente-diagnostics.txt"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        var lines: [String] = []
        lines.append("Aidente Diagnostics")
        lines.append("Generated: \(Date())")
        lines.append("")

        if let hw = viewModel.hardwareInfo {
            lines.append("Model: \(hw.modelIdentifier)")
            lines.append("Chip: \(hw.chipFamily.rawValue)")
            lines.append("Support: \(hw.support.rawValue)")
        }

        lines.append("")
        lines.append("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("Helper Installed: \(viewModel.helperInstalled)")
        lines.append("Helper Version: \(viewModel.helperVersion)")

        if let status = viewModel.batteryStatus {
            lines.append("")
            lines.append("Battery: \(status.currentPercent)%")
            lines.append("Health: \(String(format: "%.1f%%", status.healthPercent))")
            lines.append("Cycles: \(status.cycleCount)")
            lines.append("Temp: \(String(format: "%.1f°C", status.temperature))")
            lines.append("Charging: \(status.isCharging)")
            lines.append("AC: \(status.isACConnected)")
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
