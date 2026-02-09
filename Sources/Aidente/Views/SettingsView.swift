import SwiftUI
import ServiceManagement
import AidenteKit

/// App settings: experimental, helper, startup, menu bar, notifications, about.
struct SettingsView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Form {
                    Section("Charge Control") {
                        Toggle("Enable charge control", isOn: Binding(
                            get: { viewModel.experimentalEnabled },
                            set: { viewModel.setExperimentalEnabled($0) }
                        ))
                        Text("Controls charging via SMC keys. Charge control activates immediately when enabled.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if viewModel.experimentalEnabled {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(viewModel.chargeControlEnabled ? .green : .red)
                                    .frame(width: 8, height: 8)
                                Text(viewModel.chargeControlEnabled ? "Active" : "Not connected — install helper first")
                                    .font(.caption)
                                    .foregroundStyle(viewModel.chargeControlEnabled ? .green : .red)
                            }
                        }
                    }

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
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Section("Menu Bar") {
                        Toggle("Show battery percentage", isOn: $viewModel.showPercentInMenuBar)
                        Toggle("Show power (watts)", isOn: $viewModel.showWattsInMenuBar)
                        Toggle("Show hardware battery percentage", isOn: $viewModel.showHardwarePercent)
                        Toggle("Show power flow diagram", isOn: $viewModel.showPowerFlow)
                        Text("Animated diagram of power flowing between AC, system, and battery in the popover.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("Shows the raw battery percentage from hardware alongside the macOS-smoothed value.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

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

                    sleepQuitSection

                    if viewModel.supportsMagSafeLED {
                        Section("MagSafe LED") {
                            Toggle("Control MagSafe LED color", isOn: Binding(
                                get: { viewModel.magSafeLEDEnabled },
                                set: { viewModel.updateMagSafeLED($0) }
                            ))
                            Text("Green when limit reached, orange while charging toward limit. Reverts to default when disabled.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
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

                    Section("About") {
                        HStack {
                            Spacer()
                            VStack(spacing: 8) {
                                Image(systemName: "battery.100percent.circle.fill")
                                    .font(.system(size: 36))
                                    .foregroundStyle(.green)
                                Text("Aidente")
                                    .font(.headline)
                                Text("Battery charge limiter for macOS")
                                    .font(.caption)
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
        .navigationTitle("Settings")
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

        // Show warning when running outside .app bundle
        if !isRunningFromAppBundle {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.subheadline)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Not running from app bundle")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.orange)
                    Text("The helper daemon requires a signed .app bundle. Build first, then launch from the bundle.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Run in Terminal:")
                    .font(.caption.weight(.medium))

                HStack {
                    Text("./scripts/build.sh && open .build/bundle/Aidente.app")
                        .font(.system(.caption2, design: .monospaced))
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
                            .font(.caption)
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
                        .font(.subheadline)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Helper update available")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.yellow)
                        Text("Reinstall to enable new features.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Button("Reinstall Helper") {
                    viewModel.uninstallHelper()
                    // Brief delay before reinstalling
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        viewModel.installHelper()
                    }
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
                            .font(.caption)
                        Text("Install failed")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.red)
                    }
                    Text(error)
                        .font(.caption2)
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
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle("Keep charging state on quit", isOn: $viewModel.persistOnQuit)
            Text("Charging will remain paused even after quitting Aidente. Apple Silicon only.")
                .font(.caption)
                .foregroundStyle(.orange)

            Toggle("Prevent sleep until limit reached", isOn: Binding(
                get: { viewModel.preventSleepUntilLimit },
                set: { viewModel.updatePreventSleepUntilLimit($0) }
            ))
            Text("Keeps the Mac awake while charging toward the limit. Auto-releases after 4 hours.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if viewModel.controlState?.isPreventingSleep == true {
                HStack(spacing: 6) {
                    Image(systemName: "moon.zzz.fill")
                        .font(.caption)
                        .foregroundStyle(.blue)
                    Text("Sleep prevention active")
                        .font(.caption)
                        .foregroundStyle(.blue)
                }
            }
        }
    }

    private var isRunningFromAppBundle: Bool {
        Bundle.main.bundleIdentifier != nil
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
