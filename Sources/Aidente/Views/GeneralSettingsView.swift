import SwiftUI
import ServiceManagement
import AidenteKit

/// General settings: helper daemon, startup, text size, MagSafe LED, sleep & quit, about.
struct GeneralSettingsView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            MasonryLayout(columns: 2, spacing: 16) {
                helperDaemonCard
                startupCard
                appearanceCard
                sleepQuitCard

                if viewModel.supportsMagSafeLED {
                    magSafeLEDCard
                }

                #if DEBUG
                debugCard
                #endif

                batteryEducationCard
                aboutCard
            }
            .padding(20)
        }
        .navigationTitle("General")
        .onAppear { viewModel.checkHelperStatus() }
        .sheet(isPresented: $viewModel.showHelperInstallSheet) {
            HelperInstallSheet(viewModel: viewModel)
        }
    }

    // MARK: - Helper Daemon

    private var helperDaemonCard: some View {
        MetricCard(title: "Helper Daemon", icon: Image(lucide: Lucide.settings), iconColor: .orange) {
            VStack(alignment: .leading, spacing: 8) {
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
                            }
                            .buttonStyle(.capsuleSmall)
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
                        .buttonStyle(.capsule)
                    }

                    Button("Uninstall Helper & Reset") {
                        viewModel.uninstallHelper()
                    }
                    .buttonStyle(.destructiveCapsule)
                } else {
                    Button("Install Helper") {
                        viewModel.installHelper()
                    }
                    .buttonStyle(.capsule)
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
        }
    }

    // MARK: - Startup

    private var startupCard: some View {
        MetricCard(title: "Startup", icon: Image(systemName: "arrow.uturn.forward"), iconColor: .blue) {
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
            .toggleStyle(.pill)
        }
    }

    // MARK: - Appearance

    private var appearanceCard: some View {
        MetricCard(title: "Appearance", icon: Image(systemName: "textformat.size"), iconColor: .purple) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Text Size")
                    Spacer()
                    StyledPicker(
                        selection: $viewModel.uiTextSize,
                        options: [0, 1, 2, 3],
                        label: {
                            let names = ["Small", "Default", "Large", "Extra Large"]
                            return names.indices.contains($0) ? names[$0] : "Default"
                        }
                    )
                }
                Text("Adjusts text size throughout the app.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Sleep & Quit

    private var sleepQuitCard: some View {
        MetricCard(title: "Sleep & Quit", icon: Image(systemName: "moon.fill"), iconColor: .indigo) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Stop charging when sleeping", isOn: Binding(
                    get: { viewModel.inhibitChargingOnSleep },
                    set: { viewModel.updateInhibitChargingOnSleep($0) }
                ))
                .toggleStyle(.pill)
                Text("Inhibit charging when the Mac goes to sleep. Prevents overnight charging to 100%.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Keep charging state on quit", isOn: $viewModel.persistOnQuit)
                    .toggleStyle(.pill)
                Text("Charging will remain paused even after quitting Aidente. Apple Silicon only.")
                    .scaledFont(.caption)
                    .foregroundStyle(.orange)

                Toggle("Prevent sleep until limit reached", isOn: Binding(
                    get: { viewModel.preventSleepUntilLimit },
                    set: { viewModel.updatePreventSleepUntilLimit($0) }
                ))
                .toggleStyle(.pill)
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
    }

    // MARK: - MagSafe LED

    private var magSafeLEDCard: some View {
        MetricCard(title: "MagSafe LED", icon: Image(systemName: "lightbulb.fill"), iconColor: .green) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Control MagSafe LED color", isOn: Binding(
                    get: { viewModel.magSafeLEDEnabled },
                    set: { viewModel.updateMagSafeLED($0) }
                ))
                .toggleStyle(.pill)
                Text("Green when limit reached, orange while charging toward limit. Reverts to default when disabled.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Debug

    #if DEBUG
    private var debugCard: some View {
        MetricCard(title: "Debug Info", icon: Image(systemName: "ladybug.fill"), iconColor: .red) {
            VStack(alignment: .leading, spacing: 4) {
                debugRow("batteryStatus", viewModel.batteryStatus != nil ? "loaded" : "nil", viewModel.batteryStatus != nil ? .green : .red)
                debugRow("controlState", viewModel.controlState != nil ? "loaded" : "nil", viewModel.controlState != nil ? .green : .secondary)
                debugRow("currentPercent", "\(viewModel.batteryStatus?.currentPercent ?? -1)", .secondary)
                debugRow("isCharging", viewModel.batteryStatus?.isCharging == true ? "yes" : "no", .secondary)
                HStack {
                    Text("Menu bar icon")
                    Spacer()
                    let icon = debugIconName
                    Image(systemName: icon)
                    Text(icon)
                        .foregroundStyle(.secondary)
                        .font(.caption.monospaced())
                }
                debugRow("showPercentInMenuBar", viewModel.showPercentInMenuBar ? "true" : "false", .secondary)
                debugRow("showWattsInMenuBar", viewModel.showWattsInMenuBar ? "true" : "false", .secondary)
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
                debugRow("chargeControlEnabled", viewModel.chargeControlEnabled ? "true" : "false", .secondary)
                debugRow("isConnected", viewModel.isConnected ? "true" : "false", viewModel.isConnected ? .green : .red)
                debugRow("Bundle ID", Bundle.main.bundleIdentifier ?? "nil", .secondary)
            }
        }
    }

    private func debugRow(_ label: String, _ value: String, _ color: Color) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value)
                .foregroundStyle(color)
                .font(.caption.monospaced())
        }
    }
    #endif

    // MARK: - About

    // MARK: - Battery Education

    private var batteryEducationCard: some View {
        MetricCard(title: "Learn More", icon: Image(systemName: "book.fill"), iconColor: .blue) {
            VStack(alignment: .leading, spacing: 12) {
                educationItem(
                    title: "Why 80% is recommended",
                    detail: "Lithium-ion batteries degrade faster when kept at high charge levels. Limiting to 80% significantly reduces chemical stress on the cells, extending your battery's lifespan by years."
                )

                Divider()

                educationItem(
                    title: "What sailing mode does",
                    detail: "Instead of hard-stopping at a limit, sailing mode lets the battery float in a small range (e.g. 75\u{2013}80%). This reduces micro-charging cycles and SMC write frequency, further reducing wear."
                )

                Divider()

                educationItem(
                    title: "Why heat matters",
                    detail: "High temperatures accelerate battery degradation. Charging generates heat, so pausing when the battery is hot prevents compounding damage. Even a few degrees make a difference over time."
                )

                Divider()

                educationItem(
                    title: "How Aidente controls charging",
                    detail: "Aidente communicates with your Mac's System Management Controller (SMC) through a lightweight background helper. This is the same hardware interface macOS uses \u{2014} deterministic and immediate, unlike macOS's pattern-based approach."
                )

                Divider()

                Link(destination: URL(string: "https://support.apple.com/en-us/108055")!) {
                    HStack(spacing: 4) {
                        Image(systemName: "safari")
                            .scaledFont(.caption)
                        Text("Apple's battery health guide")
                            .scaledFont(.caption)
                    }
                    .foregroundStyle(.blue)
                }
            }
        }
    }

    private func educationItem(title: String, detail: String) -> some View {
        DisclosureGroup {
            Text(detail)
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 2)
        } label: {
            Text(title)
                .scaledFont(.subheadline, weight: .medium)
        }
    }

    private var aboutCard: some View {
        MetricCard(title: "About", icon: Image(systemName: "info.circle"), iconColor: .secondary) {
            VStack(spacing: 8) {
                if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
                   let icon = NSImage(contentsOf: iconURL) {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 48, height: 48)
                } else {
                    Image(systemName: "battery.100percent.circle.fill")
                        .scaledFont(size: 36)
                        .foregroundStyle(.green)
                }
                Text("Aidente")
                    .scaledFont(.headline)
                Text("Battery charge limiter for macOS")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)

                if let hw = viewModel.hardwareInfo {
                    Divider()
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

                Divider()

                Button("Run Setup Wizard Again") {
                    viewModel.showSetupWizard = true
                }
                .buttonStyle(.capsule)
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
            Image(lucide: Lucide.settings, pointSize: 36)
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
                    Image(lucide: Lucide.bell)
                        .foregroundStyle(.blue)
                }

                Label {
                    Text("You can remove it at any time from Settings \u{2192} Uninstall Helper.")
                } icon: {
                    Image(lucide: Lucide.trash2)
                        .foregroundStyle(.red)
                }
            }
            .scaledFont(.subheadline)

            Divider()

            HStack {
                Button("Cancel") {
                    dismiss()
                }
                .buttonStyle(.capsule)
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Install Helper") {
                    viewModel.confirmInstallHelper()
                    dismiss()
                }
                .buttonStyle(.capsule)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 400)
    }
}
