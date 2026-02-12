import SwiftUI
import WidgetKit
import BatteryKit

struct BatteryLevelWidgetView: View {
    let entry: BatteryEntry
    let family: WidgetFamily

    var body: some View {
        if let status = entry.status {
            switch family {
            case .systemMedium:
                mediumLayout(status)
            default:
                smallLayout(status)
            }
        } else {
            noDataView
        }
    }

    private func smallLayout(_ status: BatteryStatus) -> some View {
        VStack(spacing: 8) {
            Gauge(value: Double(status.currentPercent), in: 0...100) {
                Image(systemName: chargingIcon(status))
                    .font(.system(size: 14))
                    .foregroundStyle(gaugeColor(status))
            } currentValueLabel: {
                Text("\(status.currentPercent)%")
                    .font(.system(.title3, design: .rounded, weight: .semibold))
                    .monospacedDigit()
            }
            .gaugeStyle(.accessoryCircular)
            .tint(gaugeColor(status))

            HStack(spacing: 4) {
                Image(systemName: status.isACConnected ? "powerplug.fill" : "battery.100percent")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(status.powerSourceDescription)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if let shared = entry.sharedState, shared.chargeControlEnabled {
                Text("Limit: \(shared.chargeLimitPercent)%")
                    .font(.caption2)
                    .foregroundStyle(.blue)
            }
        }
    }

    private func mediumLayout(_ status: BatteryStatus) -> some View {
        HStack(spacing: 16) {
            Gauge(value: Double(status.currentPercent), in: 0...100) {
                Image(systemName: chargingIcon(status))
                    .font(.system(size: 14))
                    .foregroundStyle(gaugeColor(status))
            } currentValueLabel: {
                Text("\(status.currentPercent)%")
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                    .monospacedDigit()
            }
            .gaugeStyle(.accessoryCircular)
            .tint(gaugeColor(status))

            VStack(alignment: .leading, spacing: 6) {
                Text("Battery Level")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 4) {
                    Image(systemName: status.isACConnected ? "powerplug.fill" : "battery.100percent")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(status.powerSourceDescription)
                        .font(.callout)
                }

                if let shared = entry.sharedState, shared.chargeControlEnabled {
                    Text("Charge limit: \(shared.chargeLimitPercent)%")
                        .font(.caption)
                        .foregroundStyle(.blue)
                }

                if let ttf = status.timeToFull, ttf > 0 {
                    Text("\(formatMinutes(ttf)) until full")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else if let tte = status.timeToEmpty, tte > 0 {
                    Text("\(formatMinutes(tte)) remaining")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 4)
    }

    private var noDataView: some View {
        VStack(spacing: 4) {
            Image(systemName: "battery.0percent")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("No Data")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func chargingIcon(_ status: BatteryStatus) -> String {
        if status.isCharging { return "bolt.fill" }
        if status.isACConnected { return "powerplug.fill" }
        return "battery.100percent"
    }

    private func gaugeColor(_ status: BatteryStatus) -> Color {
        if status.currentPercent <= 20 { return .red }
        if status.currentPercent <= 40 { return .orange }
        return .green
    }

    private func formatMinutes(_ minutes: Int) -> String {
        let h = minutes / 60
        let m = minutes % 60
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m) min"
    }
}
