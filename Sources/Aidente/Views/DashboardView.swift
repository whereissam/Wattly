import SwiftUI
import AidenteKit

/// Card-based dashboard showing all battery metrics at a glance.
struct DashboardView: View {
    @ObservedObject var viewModel: AppViewModel

    private let columns = [
        GridItem(.flexible(), spacing: 16),
        GridItem(.flexible(), spacing: 16),
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 16) {
                batteryLevelCard
                healthCard
                temperatureCard
                cyclesCard
                powerCard
                chargeStatusCard
            }
            .padding(20)
        }
        .navigationTitle("Dashboard")
    }

    // MARK: - Cards

    private var batteryLevelCard: some View {
        MetricCard(title: "Battery Level", icon: "battery.100percent", iconColor: .green) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(viewModel.batteryStatus?.currentPercent ?? 0)%")
                    .font(.system(size: 32, weight: .medium, design: .rounded))
                    .monospacedDigit()

                HStack(spacing: 4) {
                    Image(systemName: viewModel.batteryStatus?.isACConnected == true
                          ? "powerplug.fill" : "battery.100percent")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(viewModel.batteryStatus?.powerSourceDescription ?? "Unknown")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if viewModel.chargeControlEnabled {
                    Text("Limit: \(viewModel.chargeLimitPercent)%")
                        .font(.caption)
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
                    .font(.system(size: 32, weight: .medium, design: .rounded))
                    .monospacedDigit()

                if let status = viewModel.batteryStatus {
                    Text("\(status.maxCapacity) / \(status.designCapacity) mAh")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let delta = BatteryHistory.shared.healthDelta(days: 30) {
                    Text(String(format: "%+.2f%%/30d", delta))
                        .font(.caption)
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
                        .font(.system(size: 32, weight: .medium, design: .rounded))
                        .monospacedDigit()

                    Text(temperatureLabel(temp))
                        .font(.caption)
                        .foregroundStyle(tempColor)
                } else {
                    Text("--")
                        .font(.system(size: 32, weight: .medium, design: .rounded))
                }
            }
        }
    }

    private var cyclesCard: some View {
        MetricCard(title: "Cycles", icon: "arrow.triangle.2.circlepath", iconColor: .blue) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(viewModel.batteryStatus?.cycleCount ?? 0)")
                    .font(.system(size: 32, weight: .medium, design: .rounded))
                    .monospacedDigit()

                Text("of ~1000 recommended")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let delta = BatteryHistory.shared.cyclesDelta(days: 30) {
                    Text("+\(delta) in 30 days")
                        .font(.caption)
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
                        .font(.system(size: 32, weight: .medium, design: .rounded))
                        .monospacedDigit()
                } else {
                    Text("-- W")
                        .font(.system(size: 32, weight: .medium, design: .rounded))
                }

                if let status = viewModel.batteryStatus {
                    Text(String(format: "%.2fV / %.0f mA", status.voltage, status.amperage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var chargeStatusCard: some View {
        MetricCard(title: "Charge Status", icon: "bolt.batteryblock", iconColor: statusColor) {
            VStack(alignment: .leading, spacing: 4) {
                Text(chargeStatusLabel)
                    .font(.system(size: 20, weight: .medium, design: .rounded))

                if let state = viewModel.controlState {
                    Text(state.statusDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if state.confidence == .degraded {
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.caption2)
                                .foregroundStyle(.yellow)
                            Text("Confidence degraded")
                                .font(.caption2)
                                .foregroundStyle(.yellow)
                        }
                    }
                }

                if let ttf = viewModel.batteryStatus?.timeToFull, ttf > 0 {
                    Text(formatMinutes(ttf) + " to full")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if let tte = viewModel.batteryStatus?.timeToEmpty, tte > 0 {
                    Text(formatMinutes(tte) + " remaining")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if viewModel.controlState?.isHeatProtectionActive == true {
                    HStack(spacing: 4) {
                        Image(systemName: "thermometer.sun.fill")
                            .font(.caption2)
                            .foregroundStyle(.red)
                        Text("Heat protection active")
                            .font(.caption2)
                            .foregroundStyle(.red)
                    }
                }
            }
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
