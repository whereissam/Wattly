import SwiftUI
import AidenteKit
import LucideIcons

/// Menu bar popover with full battery status, controls, and quick actions.
struct CompactPopover: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.openWindow) private var openWindow
    @State private var showStats = false

    var body: some View {
        VStack(spacing: 0) {
            // Managed policy banner
            if viewModel.managedPolicy.isManaged {
                managedPolicyBanner
            }

            // Session conflict banner
            if viewModel.hasSessionConflict {
                sessionConflictBanner
            }

            // Heat protection banner
            if viewModel.controlState?.isHeatProtectionActive == true {
                heatProtectionBanner
            }

            // Calibration progress indicator
            if viewModel.isCalibrating, let calState = viewModel.calibrationState {
                calibrationBanner(calState)
            }

            // Header: battery percentage + health ring
            headerSection

            Divider()

            if showStats {
                statsSection
            } else {
                controlSection
            }

            // Power flow diagram
            if viewModel.showPowerFlow, let status = viewModel.batteryStatus {
                Divider()
                powerFlowSection(status)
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
                .scaledFont(.caption)
                .foregroundStyle(.red)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.red.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 8)
    }

    // MARK: - Calibration Banner

    private func calibrationBanner(_ state: CalibrationController.CalibrationState) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(.orange)
                Text(state.phaseDescription)
                    .scaledFont(.caption, weight: .medium)
                    .foregroundStyle(.orange)
            }
            ProgressView(value: state.progress)
                .tint(.orange)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 8)
    }

    // MARK: - Managed Policy Banner

    private var managedPolicyBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.fill")
                .foregroundStyle(.secondary)
            Text("Managed by your organization")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.gray.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 8)
    }

    // MARK: - Session Conflict Banner

    private var sessionConflictBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "person.2.fill")
                .foregroundStyle(.purple)
            Text("Another session is controlling charging")
                .scaledFont(.caption)
                .foregroundStyle(.purple)
            Spacer()
            Button {
                viewModel.takeSessionControl()
            } label: {
                Text("Take Control")
                    .scaledFont(.caption2)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.purple)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.purple.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 8)
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(viewModel.batteryStatus?.currentPercent ?? 0)%")
                        .scaledFont(size: 40, weight: .medium, design: .rounded)
                        .monospacedDigit()

                    if viewModel.showHardwarePercent,
                       let raw = viewModel.batteryStatus?.rawPercent,
                       raw != viewModel.batteryStatus?.currentPercent {
                        Text("HW: \(raw)%")
                            .scaledFont(size: 13, weight: .medium, design: .rounded)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 4) {
                    Image(systemName: viewModel.batteryStatus?.isACConnected == true
                          ? "powerplug.fill" : "battery.100percent")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)

                    Text(viewModel.batteryStatus?.powerSourceDescription ?? "Unknown")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)

                    if viewModel.controlState?.isDischarging == true {
                        Text("Discharging")
                            .scaledFont(.caption)
                            .foregroundStyle(.orange)
                    } else if viewModel.batteryStatus?.isCharging == true {
                        Text("Charging")
                            .scaledFont(.caption)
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
                            .scaledFont(size: 11, weight: .medium)
                    }
                    .frame(width: 50, height: 50)

                    if let delta = BatteryHistory.shared.healthDelta(days: 30) {
                        Text(String(format: "%+.1f%%/30d", delta))
                            .scaledFont(size: 9)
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
                        .scaledFont(.subheadline, weight: .medium)

                    if viewModel.experimentalEnabled {
                        Text("Experimental")
                            .scaledFont(size: 9, weight: .medium)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.orange.opacity(0.2))
                            .foregroundStyle(.orange)
                            .clipShape(Capsule())
                    }

                    Spacer()

                    Text("\(viewModel.chargeLimitPercent)%")
                        .scaledFont(.subheadline, monospacedDigit: true)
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

            // Status hints
            if !viewModel.experimentalEnabled {
                HStack(spacing: 4) {
                    Image(systemName: "info.circle")
                        .scaledFont(.caption2)
                        .foregroundStyle(.secondary)
                    Text("Enable charge control in Settings to enforce limits.")
                        .scaledFont(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if viewModel.chargeControlEnabled {
                HStack(spacing: 4) {
                    Circle()
                        .fill(.green)
                        .frame(width: 6, height: 6)
                    Text("Charge control active")
                        .scaledFont(.caption2)
                        .foregroundStyle(.green)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.circle")
                        .scaledFont(.caption2)
                        .foregroundStyle(.red)
                    Text("Helper not connected — install in Settings.")
                        .scaledFont(.caption2)
                        .foregroundStyle(.red)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let state = viewModel.controlState {
                if state.isDischarging {
                    VStack(spacing: 4) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(.orange)
                                .frame(width: 6, height: 6)
                            Text("\(viewModel.batteryStatus?.currentPercent ?? 0)% → \(state.limitPercent)%")
                                .scaledFont(.caption, monospacedDigit: true)
                                .foregroundStyle(.orange)
                            Spacer()
                            Button {
                                viewModel.updateDischargeEnabled(false)
                            } label: {
                                Text("Cancel")
                                    .scaledFont(.caption2)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.orange)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if let current = viewModel.batteryStatus?.currentPercent, current > state.limitPercent {
                            let total = Double(100 - state.limitPercent)
                            let remaining = Double(current - state.limitPercent)
                            ProgressView(value: 1.0 - remaining / max(total, 1))
                                .tint(.orange)
                        }
                    }
                } else {
                    Text(state.statusDescription)
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if state.confidence == .degraded {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .scaledFont(.caption2)
                            .foregroundStyle(.yellow)
                        Text("Control confidence degraded")
                            .scaledFont(.caption2)
                            .foregroundStyle(.yellow)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if state.isPreventingSleep {
                    HStack(spacing: 4) {
                        Image(systemName: "moon.zzz.fill")
                            .scaledFont(.caption2)
                            .foregroundStyle(.blue)
                        Text("Preventing sleep until \(state.limitPercent)%")
                            .scaledFont(.caption2)
                            .foregroundStyle(.blue)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            // Active schedule indicator
            if let schedule = viewModel.activeSchedule {
                HStack(spacing: 4) {
                    Image(systemName: "calendar.badge.clock")
                        .scaledFont(.caption2)
                        .foregroundStyle(.blue)
                    Text(schedule.name)
                        .scaledFont(.caption2)
                        .foregroundStyle(.blue)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Discharge button
            if viewModel.supportsDischarge && viewModel.chargeControlEnabled
                && viewModel.controlState?.isDischarging != true {
                Button {
                    viewModel.updateDischargeEnabled(true)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.down.to.line")
                            .scaledFont(.caption2)
                        Text("Discharge to \(viewModel.chargeLimitPercent)%")
                            .scaledFont(.caption2)
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.orange)
                .disabled(!viewModel.canStartDischarge)
                .opacity(viewModel.canStartDischarge ? 1.0 : 0.5)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Top Up / Override status
            if let override = viewModel.chargeOverride {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(override.mode == .untilUnplug
                             ? "Charging to 100% — reverts on unplug"
                             : "Charging to 100%")
                            .scaledFont(.caption2, weight: .medium)
                            .foregroundStyle(.blue)
                        Text(override.remainingDescription)
                            .scaledFont(size: 10)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        viewModel.cancelChargeOverride()
                    } label: {
                        Text("Cancel")
                            .scaledFont(.caption2)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.blue)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if viewModel.chargeControlEnabled
                        && viewModel.chargeLimitPercent < 100
                        && viewModel.batteryStatus?.isACConnected == true {
                Button {
                    viewModel.startTopUp()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "bolt.fill")
                            .scaledFont(.caption2)
                        Text("Top Up to 100%")
                            .scaledFont(.caption2)
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.blue)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: - Stats

    private var statsSection: some View {
        VStack(spacing: 8) {
            // Health
            statRow(icon: "heart.fill", label: "Health",
                    value: viewModel.batteryStatus.map { String(format: "%.1f%%", $0.healthPercent) } ?? "\u{2014}",
                    detail: viewModel.batteryStatus.map { "\($0.maxCapacity) / \($0.designCapacity) mAh" })

            // Battery percent (macOS vs hardware)
            if let status = viewModel.batteryStatus, let raw = status.rawPercent {
                statRow(icon: "percent", label: "Battery",
                        value: "\(status.currentPercent)%",
                        detail: "HW: \(raw)%")
            }

            // Cycles
            statRow(icon: "arrow.triangle.2.circlepath", label: "Cycle Count",
                    value: viewModel.batteryStatus.map { "\($0.cycleCount)" } ?? "\u{2014}",
                    detail: "of ~1000 recommended")

            // Temperature
            if let temp = viewModel.batteryStatus?.temperature, temp > 0 {
                statRow(icon: "thermometer.medium", label: "Temperature",
                        value: String(format: "%.1f\u{00B0}C", temp),
                        color: temperatureColor(temp))
            }

            // Power
            if let status = viewModel.batteryStatus {
                let watts = status.voltage * abs(status.amperage) / 1000.0
                statRow(icon: "bolt.circle", label: "Power",
                        value: String(format: "%.1f W", watts),
                        detail: String(format: "%.2fV / %.0f mA", status.voltage, status.amperage))
            }

            // Time estimates
            if let ttf = viewModel.batteryStatus?.timeToFull, ttf > 0 {
                statRow(icon: "clock.fill", label: "Time to Full", value: formatMinutes(ttf))
            }
            if let tte = viewModel.batteryStatus?.timeToEmpty, tte > 0 {
                statRow(icon: "clock", label: "Remaining", value: formatMinutes(tte))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func statRow(icon: String, label: String, value: String,
                         detail: String? = nil, color: Color? = nil) -> some View {
        HStack {
            Image(systemName: icon)
                .scaledFont(.caption)
                .foregroundStyle(color ?? .secondary)
                .frame(width: 16)
            Text(label)
                .scaledFont(.subheadline)
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text(value)
                    .scaledFont(.subheadline, weight: .medium, monospacedDigit: true)
                    .foregroundStyle(color ?? .primary)
                if let detail {
                    Text(detail)
                        .scaledFont(size: 10)
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    // MARK: - Power Flow

    private func powerFlowSection(_ status: BatteryStatus) -> some View {
        DisclosureGroup {
            PowerFlowView(data: PowerFlowData.from(status))
                .padding(.top, 4)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.left.arrow.right")
                    .scaledFont(.caption2)
                Text("Power Flow")
                    .scaledFont(.caption)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
    }

    // MARK: - Footer

    private var footerSection: some View {
        HStack {
            Button {
                showStats.toggle()
            } label: {
                Group {
                    if showStats {
                        Image(systemName: "chevron.left")
                            .scaledFont(.caption)
                    } else {
                        Image(lucide: Lucide.chartBar, pointSize: 12)
                    }
                }
                Text(showStats ? "Back" : "Stats")
                    .scaledFont(.caption)
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            } label: {
                Image(lucide: Lucide.appWindowMac, pointSize: 12)
                Text("Open Aidente")
                    .scaledFont(.caption)
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                viewModel.onQuit()
                NSApp.terminate(nil)
            } label: {
                Image(lucide: Lucide.power, pointSize: 12)
                Text("Quit")
                    .scaledFont(.caption)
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

    private func temperatureColor(_ temp: Double) -> Color {
        switch temp {
        case ..<35: return .green
        case ..<40: return .yellow
        default: return .red
        }
    }

    private func formatMinutes(_ minutes: Int) -> String {
        let h = minutes / 60
        let m = minutes % 60
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m) min"
    }
}
