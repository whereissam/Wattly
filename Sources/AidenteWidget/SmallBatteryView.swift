import SwiftUI
import WidgetKit
import BatteryKit

struct SmallBatteryView: View {
    let entry: BatteryEntry

    var body: some View {
        if let status = entry.status {
            VStack(spacing: 0) {
                // Battery ring
                ZStack {
                    Circle()
                        .stroke(gaugeColor(status).opacity(0.15), lineWidth: 6)
                    Circle()
                        .trim(from: 0, to: Double(status.currentPercent) / 100.0)
                        .stroke(
                            gaugeColor(status),
                            style: StrokeStyle(lineWidth: 6, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))

                    VStack(spacing: 0) {
                        Image(systemName: chargingIcon(status))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(gaugeColor(status).opacity(0.7))
                        Text("\(status.currentPercent)")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("%")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 72, height: 72)

                Spacer().frame(height: 8)

                // Status pill
                HStack(spacing: 4) {
                    Circle()
                        .fill(statusDotColor(status))
                        .frame(width: 5, height: 5)
                    Text(statusLabel(status))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                // Charge limit indicator
                if let shared = entry.sharedState, shared.chargeControlEnabled {
                    Text("Limit \(shared.chargeLimitPercent)%")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.blue.opacity(0.8))
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .containerBackground(for: .widget) {
                Color.clear
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "battery.0percent")
                    .font(.system(size: 28))
                    .foregroundStyle(.quaternary)
                Text("No Data")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .containerBackground(for: .widget) {
                Color.clear
            }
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

    private func statusDotColor(_ status: BatteryStatus) -> Color {
        if status.isCharging { return .green }
        if status.isACConnected { return .yellow }
        return .secondary
    }

    private func statusLabel(_ status: BatteryStatus) -> String {
        if status.isCharging { return "Charging" }
        if status.isACConnected { return "On AC" }
        return "Battery"
    }
}
