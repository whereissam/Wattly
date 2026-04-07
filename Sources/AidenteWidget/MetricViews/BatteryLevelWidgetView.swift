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
        VStack(spacing: 0) {
            ZStack {
                Circle()
                    .stroke(gaugeColor(status).opacity(0.12), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: Double(status.currentPercent) / 100.0)
                    .stroke(gaugeColor(status), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))

                VStack(spacing: 0) {
                    Image(systemName: chargingIcon(status))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(gaugeColor(status).opacity(0.7))
                    Text("\(status.currentPercent)")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("%")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 68, height: 68)

            Spacer().frame(height: 6)

            HStack(spacing: 4) {
                Circle()
                    .fill(status.isCharging ? .green : status.isACConnected ? .yellow : .secondary.opacity(0.5))
                    .frame(width: 4, height: 4)
                Text(status.powerSourceDescription)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            if let shared = entry.sharedState, shared.chargeControlEnabled {
                Text("Limit \(shared.chargeLimitPercent)%")
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(.blue.opacity(0.8))
                    .padding(.top, 2)
            }
        }
    }

    private func mediumLayout(_ status: BatteryStatus) -> some View {
        HStack(spacing: 16) {
            // Ring gauge
            ZStack {
                Circle()
                    .stroke(gaugeColor(status).opacity(0.12), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: Double(status.currentPercent) / 100.0)
                    .stroke(gaugeColor(status), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))

                VStack(spacing: 0) {
                    Image(systemName: chargingIcon(status))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(gaugeColor(status).opacity(0.7))
                    Text("\(status.currentPercent)")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("%")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 80, height: 80)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text("BATTERY LEVEL")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .tracking(0.5)
                }

                HStack(spacing: 4) {
                    Circle()
                        .fill(status.isCharging ? .green : status.isACConnected ? .yellow : .secondary.opacity(0.5))
                        .frame(width: 5, height: 5)
                    Text(status.powerSourceDescription)
                        .font(.system(size: 12, weight: .medium))
                }

                if let shared = entry.sharedState, shared.chargeControlEnabled {
                    HStack(spacing: 3) {
                        Image(systemName: "bolt.badge.checkmark")
                            .font(.system(size: 9))
                            .foregroundStyle(.blue)
                        Text("Charge limit: \(shared.chargeLimitPercent)%")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.blue.opacity(0.8))
                    }
                }

                if let ttf = status.timeToFull, ttf > 0 {
                    timeTag(text: "\(formatMinutes(ttf)) until full", color: .green)
                } else if let tte = status.timeToEmpty, tte > 0 {
                    timeTag(text: "\(formatMinutes(tte)) remaining", color: .orange)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func timeTag(text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 4))
    }

    private var noDataView: some View {
        VStack(spacing: 6) {
            Image(systemName: "battery.0percent")
                .font(.system(size: 28))
                .foregroundStyle(.quaternary)
            Text("No Data")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.tertiary)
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
