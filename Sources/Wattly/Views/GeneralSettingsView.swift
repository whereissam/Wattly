import SwiftUI
import ServiceManagement
import WattlyKit

/// General settings — AlDente-style vertical list layout.
struct GeneralSettingsView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        SettingsPage {
            quickActionsSection
            helperSection
            otherSection
            PhoneLinkSection()
            shortcutsSection

            if viewModel.supportsMagSafeLED {
                magSafeLEDSection
            }

            sleepQuitSection

            #if DEBUG
            debugSection
            #endif

            aboutSection
        }
        .navigationTitle("General")
        .onAppear { viewModel.checkHelperStatus() }
        .sheet(isPresented: $viewModel.showHelperInstallSheet) {
            HelperInstallSheet(viewModel: viewModel)
        }
    }

    // MARK: - Quick Actions

    private var quickActionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(Image(systemName: "bolt"), "Quick Actions")

            HStack(spacing: 8) {
                quickActionButton("Run Setup Again") {
                    viewModel.showSetupWizard = true
                }

                if viewModel.helperInstalled {
                    quickActionButton("Reset Settings") {
                        viewModel.resetChargingToDefault()
                    }
                }
            }
        }
    }

    private func quickActionButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
        } label: {
            Text(localized: title)
        }
        .buttonStyle(.capsuleSmall)
    }

    // MARK: - Helper Daemon

    private var helperSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionRow(Image(systemName: "lock.shield"), "Helper Daemon") {
                Text(viewModel.helperInstalled ? "Installed" : "Not Installed")
                    .scaledFont(.caption, weight: .medium)
                    .foregroundStyle(viewModel.helperInstalled ? .green : .secondary)
            }

            if !isRunningFromAppBundle {
                StatusPill(text: "Not running from app bundle — build first, then launch from .app.", color: .orange)

                GroupedCard {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Run in Terminal:")
                            .scaledFont(.caption, weight: .medium)
                        HStack {
                            Text("./scripts/build.sh && open .build/bundle/Wattly.app")
                                .scaledFont(size: 9, design: .monospaced)
                                .textSelection(.enabled)
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                            Button {
                                let cmd = "./scripts/build.sh && open .build/bundle/Wattly.app"
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(cmd, forType: .string)
                            } label: {
                                Image(systemName: "doc.on.doc")
                            }
                            .buttonStyle(.capsuleSmall)
                        }
                    }
                }
            }

            if viewModel.helperInstalled {
                if !viewModel.helperVersion.isEmpty {
                    GroupedCard {
                        HStack {
                            Image(systemName: "shippingbox")
                                .scaledFont(.caption, weight: .semibold)
                                .foregroundStyle(.secondary)
                            Text("Version")
                                .scaledFont(.caption, weight: .medium)
                            Spacer()
                            Text(viewModel.helperVersion)
                                .scaledFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if viewModel.helperVersionMismatch {
                    StatusPill(text: "Helper update available — reinstall to enable new features.", color: .yellow)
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
                .buttonStyle(.capsuleProminent)
                .disabled(!isRunningFromAppBundle)

                if let error = viewModel.helperInstallError {
                    StatusPill(text: error, color: .red)
                }
            }
        }
    }

    // MARK: - Other

    private var otherSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(Image(systemName: "slider.horizontal.3"), "Other")

            GroupedCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionToggleRow(Image(systemName: "play.square"), "Launch at Login",
                                     isOn: Binding(
                                        get: { SMAppService.mainApp.status == .enabled },
                                        set: { enabled in
                                            if enabled { try? SMAppService.mainApp.register() }
                                            else { try? SMAppService.mainApp.unregister() }
                                        }
                                     ))

                    Divider()

                    SectionRow(Image(systemName: "textformat.size"), "Text Size") {
                        PillSegmentedPicker(
                            selection: $viewModel.uiTextSize,
                            options: [0, 1, 2, 3],
                            label: {
                                let names = ["Small", "Default", "Large", "Largest"]
                                return names.indices.contains($0) ? names[$0] : "Default"
                            }
                        )
                    }
                }
            }
        }
    }

    // MARK: - Keyboard Shortcuts

    private var shortcutsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(Image(systemName: "command"), "Keyboard Shortcuts")

            GroupedCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionToggleRow(Image(systemName: "keyboard"), "Global Shortcuts",
                                     tooltip: "Work from any app. No Accessibility permission needed.",
                                     isOn: Binding(
                                        get: { viewModel.globalShortcutsEnabled },
                                        set: { enabled in
                                            viewModel.globalShortcutsEnabled = enabled
                                            (NSApp.delegate as? AppDelegate)?.applyHotKeys()
                                        }
                                     ))

                    ForEach(GlobalHotKeys.Action.allCases, id: \.rawValue) { action in
                        HStack {
                            Text(localized: action.title)
                                .scaledFont(.callout)
                                .foregroundStyle(viewModel.globalShortcutsEnabled ? .primary : .secondary)
                            Spacer()
                            Text(action.display)
                                .scaledFont(.callout, weight: .medium, monospacedDigit: true)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .padding(.leading, 28)
                    }
                }
            }
        }
    }

    // MARK: - MagSafe LED

    private var magSafeLEDSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(Image(systemName: "lightbulb"), "MagSafe LED")

            GroupedCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionToggleRow(Image(systemName: "powerplug"), "Control LED Color",
                                     tooltip: "Green when limit reached, orange while charging.",
                                     isOn: Binding(
                                        get: { viewModel.magSafeLEDEnabled },
                                        set: { viewModel.updateMagSafeLED($0) }
                                     ))
                }
            }
        }
    }

    // MARK: - Sleep & Quit

    private var sleepQuitSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(Image(systemName: "moon.stars"), "Sleep Behavior")

            GroupedCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionToggleRow(Image(systemName: "bed.double"), "Stop charging when sleeping",
                                     tooltip: "Inhibit charging when Mac goes to sleep. Prevents overnight charging to 100%.",
                                     isOn: Binding(
                                        get: { viewModel.inhibitChargingOnSleep },
                                        set: { viewModel.updateInhibitChargingOnSleep($0) }
                                     ))

                    Divider()

                    SectionToggleRow(Image(systemName: "externaldrive"), "Keep charging state on quit",
                                     tooltip: "Charging will remain paused even after quitting. Apple Silicon only.",
                                     isOn: $viewModel.persistOnQuit)

                    Divider()

                    SectionToggleRow(Image(systemName: "cup.and.saucer"), "Prevent sleep until limit",
                                     tooltip: "Keeps Mac awake while charging toward the limit. Auto-releases after 4 hours.",
                                     isOn: Binding(
                                        get: { viewModel.preventSleepUntilLimit },
                                        set: { viewModel.updatePreventSleepUntilLimit($0) }
                                     ))
                }
            }

            if viewModel.controlState?.isPreventingSleep == true {
                StatusPill(text: "Sleep prevention active.", color: Brand.accent)
            }
        }
    }

    // MARK: - Debug

    #if DEBUG
    private var debugSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(Image(systemName: "ladybug"), "Debug Info")

            GroupedCard {
                VStack(alignment: .leading, spacing: 6) {
                    debugRow("batteryStatus", viewModel.batteryStatus != nil ? "loaded" : "nil", viewModel.batteryStatus != nil ? .green : .red)
                    debugRow("controlState", viewModel.controlState != nil ? "loaded" : "nil", viewModel.controlState != nil ? .green : .secondary)
                    debugRow("currentPercent", "\(viewModel.batteryStatus?.currentPercent ?? -1)", .secondary)
                    debugRow("isCharging", viewModel.batteryStatus?.isCharging == true ? "yes" : "no", .secondary)
                    debugRow("chargeControlEnabled", viewModel.chargeControlEnabled ? "true" : "false", .secondary)
                    debugRow("isConnected", viewModel.isConnected ? "true" : "false", viewModel.isConnected ? .green : .red)
                    debugRow("Bundle ID", Bundle.main.bundleIdentifier ?? "nil", .secondary)
                }
            }
        }
    }

    private func debugRow(_ label: String, _ value: String, _ color: Color) -> some View {
        HStack {
            Text(localized: label)
                .scaledFont(.body)
            Spacer()
            Text(value)
                .foregroundStyle(color)
                .scaledFont(size: 12, design: .monospaced)
        }
    }
    #endif

    // MARK: - About

    private var aboutSection: some View {
        VStack(spacing: 12) {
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

            Text("Wattly")
                .scaledFont(.title3, weight: .semibold)
            Text("Battery charge limiter for macOS")
                .scaledFont(.callout)
                .foregroundStyle(.secondary)

            if let hw = viewModel.hardwareInfo {
                GroupedCard {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Hardware")
                                .scaledFont(.body)
                            Spacer()
                            Text("\(hw.modelIdentifier) (\(hw.chipName))")
                                .scaledFont(.body)
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            Text("Support")
                                .scaledFont(.body)
                            Spacer()
                            Text(localized: hw.support.rawValue)
                                .scaledFont(.body)
                                .foregroundStyle(hw.support == .full ? .green : .orange)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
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
                .scaledFont(size: 34, weight: .semibold)
                .foregroundStyle(.secondary)

            Text("Install Background Helper")
                .scaledFont(.headline)

            VStack(alignment: .leading, spacing: 10) {
                Label {
                    Text("Wattly needs a background helper to communicate with battery hardware.")
                } icon: {
                    Image(systemName: "battery.100percent")
                        .frame(width: 22)
                }

                Label {
                    Text("macOS will show a \"Background Items Added\" notification — this is expected.")
                } icon: {
                    Image(systemName: "bell")
                        .frame(width: 22)
                }

                Label {
                    Text("You can remove it at any time from Settings → Uninstall Helper.")
                } icon: {
                    Image(systemName: "trash")
                        .frame(width: 22)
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
                .buttonStyle(.capsuleProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 400)
    }
}
