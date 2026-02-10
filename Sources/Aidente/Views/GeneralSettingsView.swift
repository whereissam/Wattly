import SwiftUI
import ServiceManagement
import AidenteKit

/// General settings: helper daemon, startup, text size, MagSafe LED, sleep & quit, about.
struct GeneralSettingsView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Form {
                    Section("Helper Daemon") {
                        helperDaemonSection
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

                    Section("Appearance") {
                        HStack {
                            Text("Text Size")
                            Spacer()
                            Picker("", selection: $viewModel.uiTextSize) {
                                Text("Small").tag(0)
                                Text("Default").tag(1)
                                Text("Large").tag(2)
                                Text("Extra Large").tag(3)
                            }
                            .frame(width: 140)
                        }
                        Text("Adjusts text size throughout the app.")
                            .scaledFont(.caption)
                            .foregroundStyle(.secondary)
                    }

                    sleepQuitSection

                    if viewModel.supportsMagSafeLED {
                        Section("MagSafe LED") {
                            Toggle("Control MagSafe LED color", isOn: Binding(
                                get: { viewModel.magSafeLEDEnabled },
                                set: { viewModel.updateMagSafeLED($0) }
                            ))
                            Text("Green when limit reached, orange while charging toward limit. Reverts to default when disabled.")
                                .scaledFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    #if DEBUG
                    Section("Debug Info") {
                        HStack {
                            Text("batteryStatus")
                            Spacer()
                            Text(viewModel.batteryStatus != nil ? "loaded" : "nil")
                                .foregroundStyle(viewModel.batteryStatus != nil ? .green : .red)
                        }
                        HStack {
                            Text("controlState")
                            Spacer()
                            Text(viewModel.controlState != nil ? "loaded" : "nil")
                                .foregroundStyle(viewModel.controlState != nil ? .green : .secondary)
                        }
                        HStack {
                            Text("currentPercent")
                            Spacer()
                            Text("\(viewModel.batteryStatus?.currentPercent ?? -1)")
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            Text("isCharging")
                            Spacer()
                            Text("\(viewModel.batteryStatus?.isCharging == true ? "yes" : "no")")
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            Text("Menu bar icon")
                            Spacer()
                            let icon = debugIconName
                            Image(systemName: icon)
                            Text(icon)
                                .foregroundStyle(.secondary)
                                .font(.caption.monospaced())
                        }
                        HStack {
                            Text("showPercentInMenuBar")
                            Spacer()
                            Text(viewModel.showPercentInMenuBar ? "true" : "false")
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            Text("showWattsInMenuBar")
                            Spacer()
                            Text(viewModel.showWattsInMenuBar ? "true" : "false")
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            Text("currentWatts")
                            Spacer()
                            if let w = viewModel.currentWatts {
                                Text(String(format: "%.1f W", w))
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("nil")
                                    .foregroundStyle(.red)
                            }
                        }
                        HStack {
                            Text("chargeControlEnabled")
                            Spacer()
                            Text(viewModel.chargeControlEnabled ? "true" : "false")
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            Text("isConnected")
                            Spacer()
                            Text(viewModel.isConnected ? "true" : "false")
                                .foregroundStyle(viewModel.isConnected ? .green : .red)
                        }
                        HStack {
                            Text("Bundle ID")
                            Spacer()
                            Text(Bundle.main.bundleIdentifier ?? "nil")
                                .foregroundStyle(.secondary)
                                .font(.caption.monospaced())
                        }
                    }
                    #endif

                    Section("About") {
                        HStack {
                            Spacer()
                            VStack(spacing: 8) {
                                Image(systemName: "battery.100percent.circle.fill")
                                    .scaledFont(size: 36)
                                    .foregroundStyle(.green)
                                Text("Aidente")
                                    .scaledFont(.headline)
                                Text("Battery charge limiter for macOS")
                                    .scaledFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }

                        if let hw = viewModel.hardwareInfo {
                            HStack {
                                Text("Hardware")
                                Spacer()
                                Text("\(hw.modelIdentifier) (\(hw.chipFamily.rawValue))")
                                    .foregroundStyle(.secondary)
                            }
                            HStack {
                                Text("Support")
                                Spacer()
                                Text(hw.support.rawValue)
                                    .foregroundStyle(hw.support == .full ? .green : .orange)
                            }
                        }
                    }
                }
                .formStyle(.grouped)
            }
        }
        .navigationTitle("General")
        .onAppear { viewModel.checkHelperStatus() }
        .sheet(isPresented: $viewModel.showHelperInstallSheet) {
            HelperInstallSheet(viewModel: viewModel)
        }
    }

    // MARK: - Helper Daemon Section

    @ViewBuilder
    private var helperDaemonSection: some View {
        HStack {
            Text("Status")
            Spacer()
            Text(viewModel.helperInstalled ? "Installed" : "Not Installed")
                .foregroundStyle(viewModel.helperInstalled ? .green : .secondary)
        }

        if !isRunningFromAppBundle {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .scaledFont(.subheadline)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Not running from app bundle")
                        .scaledFont(.caption, weight: .medium)
                        .foregroundStyle(.orange)
                    Text("The helper daemon requires a signed .app bundle. Build first, then launch from the bundle.")
                        .scaledFont(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Run in Terminal:")
                    .scaledFont(.caption, weight: .medium)

                HStack {
                    Text("./scripts/build.sh && open .build/bundle/Aidente.app")
                        .scaledFont(size: 9, design: .monospaced)
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))

                    Button {
                        let cmd = "./scripts/build.sh && open .build/bundle/Aidente.app"
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(cmd, forType: .string)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .scaledFont(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Copy command")
                }
            }
        }

        if viewModel.helperInstalled {
            if !viewModel.helperVersion.isEmpty {
                HStack {
                    Text("Version")
                    Spacer()
                    Text(viewModel.helperVersion)
                        .foregroundStyle(.secondary)
                }
            }

            if viewModel.helperVersionMismatch {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                        .scaledFont(.subheadline)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Helper update available")
                            .scaledFont(.caption, weight: .medium)
                            .foregroundStyle(.yellow)
                        Text("Reinstall to enable new features.")
                            .scaledFont(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Button("Reinstall Helper") {
                    viewModel.reinstallHelper()
                }
            }

            Button("Uninstall Helper & Reset") {
                viewModel.uninstallHelper()
            }
        } else {
            Button("Install Helper") {
                viewModel.installHelper()
            }
            .disabled(!isRunningFromAppBundle)

            if let error = viewModel.helperInstallError {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.red)
                            .scaledFont(.caption)
                        Text("Install failed")
                            .scaledFont(.caption, weight: .medium)
                            .foregroundStyle(.red)
                    }
                    Text(error)
                        .scaledFont(.caption2)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        }
    }

    // MARK: - Sleep & Quit Section

    private var sleepQuitSection: some View {
        Section("Sleep & Quit") {
            Toggle("Stop charging when sleeping", isOn: Binding(
                get: { viewModel.inhibitChargingOnSleep },
                set: { viewModel.updateInhibitChargingOnSleep($0) }
            ))
            Text("Inhibit charging when the Mac goes to sleep. Prevents overnight charging to 100%.")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)

            Toggle("Keep charging state on quit", isOn: $viewModel.persistOnQuit)
            Text("Charging will remain paused even after quitting Aidente. Apple Silicon only.")
                .scaledFont(.caption)
                .foregroundStyle(.orange)

            Toggle("Prevent sleep until limit reached", isOn: Binding(
                get: { viewModel.preventSleepUntilLimit },
                set: { viewModel.updatePreventSleepUntilLimit($0) }
            ))
            Text("Keeps the Mac awake while charging toward the limit. Auto-releases after 4 hours.")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)

            if viewModel.controlState?.isPreventingSleep == true {
                HStack(spacing: 6) {
                    Image(systemName: "moon.zzz.fill")
                        .scaledFont(.caption)
                        .foregroundStyle(.blue)
                    Text("Sleep prevention active")
                        .scaledFont(.caption)
                        .foregroundStyle(.blue)
                }
            }
        }
    }

    private var isRunningFromAppBundle: Bool {
        Bundle.main.bundleIdentifier != nil
    }

    #if DEBUG
    private var debugIconName: String {
        let percent = viewModel.batteryStatus?.currentPercent ?? 0
        let isCharging = viewModel.batteryStatus?.isCharging ?? false
        let limitActive = viewModel.controlState?.isActive ?? false
        let heatActive = viewModel.controlState?.isHeatProtectionActive ?? false

        if heatActive { return "thermometer.sun.fill" }
        if isCharging { return "battery.100percent.bolt" }
        if limitActive { return "battery.75percent.circle" }

        switch percent {
        case 0..<13: return "battery.0percent"
        case 13..<38: return "battery.25percent"
        case 38..<63: return "battery.50percent"
        case 63..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
    #endif
}

// MARK: - Helper Install Pre-flight Sheet

private struct HelperInstallSheet: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "gearshape.2.fill")
                .scaledFont(size: 36)
                .foregroundStyle(.secondary)

            Text("Install Background Helper")
                .scaledFont(.headline)

            VStack(alignment: .leading, spacing: 10) {
                Label {
                    Text("Aidente needs a background helper to communicate with battery hardware.")
                } icon: {
                    Image(systemName: "bolt.batteryblock.fill")
                        .foregroundStyle(.orange)
                }

                Label {
                    Text("macOS will show a \"Background Items Added\" notification \u{2014} this is expected.")
                } icon: {
                    Image(systemName: "bell.badge.fill")
                        .foregroundStyle(.blue)
                }

                Label {
                    Text("You can remove it at any time from Settings \u{2192} Uninstall Helper.")
                } icon: {
                    Image(systemName: "trash.fill")
                        .foregroundStyle(.red)
                }
            }
            .scaledFont(.subheadline)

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
