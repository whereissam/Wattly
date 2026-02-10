import SwiftUI
import AidenteKit

/// Card-based dashboard showing all battery metrics at a glance.
struct DashboardView: View {
    @ObservedObject var viewModel: AppViewModel

    private let columns = [
        GridItem(.flexible(), spacing: 24),
        GridItem(.flexible(), spacing: 24),
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 24) {
                batteryLevelCard
                healthCard
                temperatureCard
                cyclesCard
                powerCard
                chargeStatusCard
                if let status = viewModel.batteryStatus {
                    powerFlowCard(status)
                }
            }
            .padding(28)
        }
        .navigationTitle("Dashboard")
    }

    // MARK: - Cards

    private var batteryLevelCard: some View {
        MetricCard(title: "Battery Level", icon: "battery.100percent", iconColor: .green) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(viewModel.batteryStatus?.currentPercent ?? 0)%")
                    .scaledFont(size: 36, weight: .medium, design: .rounded)
                    .monospacedDigit()

                HStack(spacing: 4) {
                    Image(systemName: viewModel.batteryStatus?.isACConnected == true
                          ? "powerplug.fill" : "battery.100percent")
                        .scaledFont(.caption2)
                        .foregroundStyle(.secondary)
                    Text(viewModel.batteryStatus?.powerSourceDescription ?? "Unknown")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }

                if viewModel.chargeControlEnabled {
                    Text("Limit: \(viewModel.chargeLimitPercent)%")
                        .scaledFont(.caption)
                        .foregroundStyle(.blue)
                }
            }
        }
    }

    private var healthCard: some View {
        MetricCard(title: "Health", icon: "heart.fill", iconColor: healthColor) {
            VStack(alignment: .leading, spacing: 4) {
                Text(viewModel.batteryStatus.map {
                    String(format: "%.1f%%", $0.healthPercent)
                } ?? "--")
                    .scaledFont(size: 36, weight: .medium, design: .rounded)
                    .monospacedDigit()

                if let status = viewModel.batteryStatus {
                    Text("\(status.maxCapacity) / \(status.designCapacity) mAh")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }

                if let delta = BatteryHistory.shared.healthDelta(days: 30) {
                    Text(String(format: "%+.2f%%/30d", delta))
                        .scaledFont(.caption)
                        .foregroundStyle(delta < 0 ? .red : .green)
                }
            }
        }
    }

    private var temperatureCard: some View {
        MetricCard(title: "Temperature", icon: "thermometer.medium", iconColor: tempColor) {
            VStack(alignment: .leading, spacing: 4) {
                if let temp = viewModel.batteryStatus?.temperature, temp > 0 {
                    Text(String(format: "%.1f\u{00B0}C", temp))
                        .scaledFont(size: 36, weight: .medium, design: .rounded)
                        .monospacedDigit()

                    Text(temperatureLabel(temp))
                        .scaledFont(.caption)
                        .foregroundStyle(tempColor)
                } else {
                    Text("--")
                        .scaledFont(size: 36, weight: .medium, design: .rounded)
                }
            }
        }
    }

    private var cyclesCard: some View {
        MetricCard(title: "Cycles", icon: "arrow.triangle.2.circlepath", iconColor: .blue) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(viewModel.batteryStatus?.cycleCount ?? 0)")
                    .scaledFont(size: 36, weight: .medium, design: .rounded)
                    .monospacedDigit()

                Text("of ~1000 recommended")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)

                if let delta = BatteryHistory.shared.cyclesDelta(days: 30) {
                    Text("+\(delta) in 30 days")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var powerCard: some View {
        MetricCard(title: "Power", icon: "bolt.circle", iconColor: .orange) {
            VStack(alignment: .leading, spacing: 4) {
                if let watts = viewModel.currentWatts {
                    Text(String(format: "%.1f W", watts))
                        .scaledFont(size: 36, weight: .medium, design: .rounded)
                        .monospacedDigit()
                } else {
                    Text("-- W")
                        .scaledFont(size: 36, weight: .medium, design: .rounded)
                }

                if let status = viewModel.batteryStatus {
                    Text(String(format: "%.2fV / %.0f mA", status.voltage, status.amperage))
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var chargeStatusCard: some View {
        MetricCard(title: "Charge Status", icon: "bolt.batteryblock", iconColor: statusColor) {
            VStack(alignment: .leading, spacing: 4) {
                Text(chargeStatusLabel)
                    .scaledFont(size: 20, weight: .medium, design: .rounded)

                if let state = viewModel.controlState {
                    Text(state.statusDescription)
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)

                    if state.confidence == .degraded {
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .scaledFont(.caption2)
                                .foregroundStyle(.yellow)
                            Text("Confidence degraded")
                                .scaledFont(.caption2)
                                .foregroundStyle(.yellow)
                        }
                    }
                }

                if let ttf = viewModel.batteryStatus?.timeToFull, ttf > 0 {
                    Text(formatMinutes(ttf) + " to full")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                } else if let tte = viewModel.batteryStatus?.timeToEmpty, tte > 0 {
                    Text(formatMinutes(tte) + " remaining")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }

                if viewModel.controlState?.isHeatProtectionActive == true {
                    HStack(spacing: 4) {
                        Image(systemName: "thermometer.sun.fill")
                            .scaledFont(.caption2)
                            .foregroundStyle(.red)
                        Text("Heat protection active")
                            .scaledFont(.caption2)
                            .foregroundStyle(.red)
                    }
                }
            }
        }
    }

    private func powerFlowCard(_ status: BatteryStatus) -> some View {
        MetricCard(title: "Power Flow", icon: "arrow.left.arrow.right", iconColor: .teal) {
            PowerFlowView(data: PowerFlowData.from(status))
        }
    }

    // MARK: - Helpers

    private var healthColor: Color {
        guard let hp = viewModel.batteryStatus?.healthPercent else { return .secondary }
        switch hp {
        case ..<70: return .red
        case ..<85: return .yellow
        default: return .green
        }
    }

    private var tempColor: Color {
        guard let temp = viewModel.batteryStatus?.temperature else { return .secondary }
        switch temp {
        case ..<35: return .green
        case ..<40: return .yellow
        default: return .red
        }
    }

    private func temperatureLabel(_ temp: Double) -> String {
        switch temp {
        case ..<35: return "Normal"
        case ..<40: return "Warm"
        default: return "Hot"
        }
    }

    private var statusColor: Color {
        if viewModel.controlState?.isHeatProtectionActive == true { return .red }
        if viewModel.batteryStatus?.isCharging == true { return .green }
        return .secondary
    }

    private var chargeStatusLabel: String {
        if viewModel.controlState?.isHeatProtectionActive == true {
            return "Paused (Heat)"
        }
        if viewModel.controlState?.isInhibiting == true {
            return "Limit Reached"
        }
        if viewModel.batteryStatus?.isCharging == true {
            return "Charging"
        }
        if viewModel.batteryStatus?.isACConnected == true {
            return "On AC Power"
        }
        return "On Battery"
    }

    private func formatMinutes(_ minutes: Int) -> String {
        let h = minutes / 60
        let m = minutes % 60
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m) min"
    }
}
