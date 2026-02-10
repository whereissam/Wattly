import SwiftUI
import WidgetKit

struct SmallBatteryView: View {
    let entry: BatteryEntry

    var body: some View {
        if let status = entry.status {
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

                HStack(spacing: 10) {
                    Label(String(format: "%.1f%%", status.healthPercent), systemImage: "heart.fill")
                        .font(.caption2)
                        .foregroundStyle(.green)

                    Label(String(format: "%.0f\u{00B0}", status.temperature), systemImage: "thermometer.medium")
                        .font(.caption2)
                        .foregroundStyle(status.temperature > 35 ? .orange : .secondary)
                }
                .imageScale(.small)
            }
            .containerBackground(.fill.tertiary, for: .widget)
        } else {
            VStack(spacing: 4) {
                Image(systemName: "battery.0percent")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("No Data")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .containerBackground(.fill.tertiary, for: .widget)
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
}

import BatteryKit
