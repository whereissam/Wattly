import SwiftUI
import AidenteKit

/// Main popover shown when clicking the menu bar icon.
struct MenuBarPopover: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.openWindow) private var openWindow
    @State private var showStats = false

    var body: some View {
        VStack(spacing: 0) {
            // Heat protection banner
            if viewModel.controlState?.isHeatProtectionActive == true {
                heatProtectionBanner
            }

            // Calibration progress indicator
            if viewModel.isCalibrating, let calState = viewModel.calibrationState {
                calibrationBanner(calState)
            }

            // Header: battery percentage
            headerSection

            Divider()

            if showStats {
                StatsView(viewModel: viewModel)
            } else {
                controlSection
            }

            Divider()

            footerSection
        }
        .padding(.vertical, 8)
    }

    // MARK: - Heat Protection Banner

    private var heatProtectionBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "thermometer.sun.fill")
                .foregroundStyle(.red)
            Text("Heat protection active — charging paused")
                .font(.caption)
                .foregroundStyle(.red)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.red.opacity(0.1))
    }

    // MARK: - Calibration Banner

    private func calibrationBanner(_ state: CalibrationController.CalibrationState) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(.orange)
                Text(state.phaseDescription)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.orange)
            }
            ProgressView(value: state.progress)
                .tint(.orange)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.1))
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(viewModel.batteryStatus?.currentPercent ?? 0)%")
                    .font(.system(size: 36, weight: .medium, design: .rounded))
                    .monospacedDigit()

                HStack(spacing: 4) {
                    Image(systemName: viewModel.batteryStatus?.isACConnected == true
                          ? "powerplug.fill" : "battery.100percent")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text(viewModel.batteryStatus?.powerSourceDescription ?? "Unknown")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if viewModel.batteryStatus?.isCharging == true {
                        Text("Charging")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }
            }

            Spacer()

            // Health ring
            if let status = viewModel.batteryStatus {
                VStack(spacing: 2) {
                    ZStack {
                        Circle()
                            .stroke(.quaternary, lineWidth: 4)
                        Circle()
                            .trim(from: 0, to: status.healthPercent / 100.0)
                            .stroke(healthColor(status.healthPercent), lineWidth: 4)
                            .rotationEffect(.degrees(-90))
                        Text("\(Int(status.healthPercent))%")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .frame(width: 44, height: 44)

                    if let delta = BatteryHistory.shared.healthDelta(days: 30) {
                        Text(String(format: "%+.1f%%/30d", delta))
                            .font(.system(size: 9))
                            .foregroundStyle(delta < 0 ? .red : .green)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: - Controls

    private var controlSection: some View {
        VStack(spacing: 12) {
            // Charge limit slider
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Charge Limit")
                        .font(.subheadline.weight(.medium))

                    if viewModel.experimentalEnabled {
                        Text("Experimental")
                            .font(.system(size: 9, weight: .medium))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.orange.opacity(0.2))
                            .foregroundStyle(.orange)
                            .clipShape(Capsule())
                    }

                    Spacer()

                    Text("\(viewModel.chargeLimitPercent)%")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Slider(
                    value: Binding(
                        get: { Double(viewModel.chargeLimitPercent) },
                        set: { viewModel.updateChargeLimit(Int($0)) }
                    ),
                    in: 20...100,
                    step: 5
                )
                .disabled(!viewModel.experimentalEnabled)
            }

            // Charge control toggle — bound to whether the user has enabled
            // control, not to the transient isInhibiting state
            Toggle(isOn: Binding(
                get: { viewModel.chargeControlEnabled },
                set: { enabled in
                    if enabled {
                        viewModel.startChargeControl()
                    } else {
                        viewModel.stopChargeControl()
                    }
                }
            )) {
                HStack {
                    Text("Pause Charging")
                        .font(.subheadline)
                    if viewModel.hardwareInfo?.support == .unsupported {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                            .help("Not supported on this hardware")
                    }
                }
            }
            .disabled(!viewModel.experimentalEnabled || viewModel.hardwareInfo?.support == .unsupported)

            // Hint when controls are disabled
            if !viewModel.experimentalEnabled {
                Text("Enable charge control in Settings > Advanced to use these controls.")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Status
            if let state = viewModel.controlState {
                Text(state.statusDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if state.confidence == .degraded {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption2)
                            .foregroundStyle(.yellow)
                        Text("Control confidence degraded")
                            .font(.caption2)
                            .foregroundStyle(.yellow)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: - Footer

    private var footerSection: some View {
        HStack {
            Button {
                showStats.toggle()
            } label: {
                Image(systemName: showStats ? "chevron.left" : "chart.bar.fill")
                    .font(.caption)
                Text(showStats ? "Back" : "Stats")
                    .font(.caption)
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                openWindow(id: "settings")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    NSApp.activate(ignoringOtherApps: true)
                    for window in NSApp.windows where window.title == "Aidente Settings" {
                        window.makeKeyAndOrderFront(nil)
                    }
                }
            } label: {
                Image(systemName: "gear")
                    .font(.caption)
                Text("Settings")
                    .font(.caption)
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                viewModel.onQuit()
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "power")
                    .font(.caption)
                Text("Quit")
                    .font(.caption)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    // MARK: - Helpers

    private func healthColor(_ percent: Double) -> Color {
        switch percent {
        case ..<70: return .red
        case ..<85: return .yellow
        default: return .green
        }
    }
}
