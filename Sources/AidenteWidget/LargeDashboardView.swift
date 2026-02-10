import SwiftUI
import Charts
import WidgetKit
import BatteryKit
import AidenteKit

struct LargeDashboardView: View {
    let entry: BatteryEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Top: battery percent + status
            headerSection

            Divider()

            // Sparklines
            HStack(spacing: 12) {
                sparklineColumn("Health", color: .green) { sample in
                    sample.healthPercent
                }
                sparklineColumn("Cycles", color: .blue) { sample in
                    Double(sample.cycleCount)
                }
                sparklineColumn("Capacity", color: .mint) { sample in
                    Double(sample.maxCapacity)
                }
            }

            Divider()

            // Bottom metrics
            bottomMetrics
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    // MARK: - Header

    @ViewBuilder
    private var headerSection: some View {
        if let status = entry.status {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: chargingIcon(status))
                            .foregroundStyle(status.isCharging ? .green : .secondary)
                        Text("\(status.currentPercent)%")
                            .font(.system(.title2, design: .rounded, weight: .semibold))
                            .monospacedDigit()
                    }
                    Text(status.isCharging ? "Charging" : status.isACConnected ? "On AC" : "On Battery")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if let watts = status.adapterWatts, status.isACConnected {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(String(format: "%.0fW", watts))
                            .font(.system(.callout, design: .rounded, weight: .medium))
                            .monospacedDigit()
                        if let name = status.adapterName, !name.isEmpty {
                            Text(name)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
        } else {
            HStack {
                Image(systemName: "battery.0percent")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text("No Battery Data")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Sparklines

    @ViewBuilder
    private func sparklineColumn(_ title: String, color: Color, value: @escaping (BatterySample) -> Double) -> some View {
        let samples = entry.samples
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)

            if samples.count >= 2 {
                Chart(samples, id: \.date) { sample in
                    LineMark(
                        x: .value("Date", sample.date),
                        y: .value(title, value(sample))
                    )
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(height: 40)
            } else {
                RoundedRectangle(cornerRadius: 4)
                    .fill(color.opacity(0.1))
                    .frame(height: 40)
                    .overlay {
                        Text("--")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Bottom Metrics

    @ViewBuilder
    private var bottomMetrics: some View {
        if let status = entry.status {
            HStack {
                metricItem(
                    icon: "thermometer.medium",
                    value: String(format: "%.1f\u{00B0}C", status.temperature),
                    color: status.temperature > 35 ? .orange : .secondary
                )
                Spacer()
                metricItem(
                    icon: "arrow.triangle.2.circlepath",
                    value: "\(status.cycleCount)",
                    color: .blue
                )
                Spacer()
                metricItem(
                    icon: "battery.100percent",
                    value: "\(status.maxCapacity) mAh",
                    color: .mint
                )
            }
        }
    }

    private func metricItem(icon: String, value: String, color: Color) -> some View {
        Label(value, systemImage: icon)
            .font(.caption2)
            .foregroundStyle(color)
            .imageScale(.small)
    }

    private func chargingIcon(_ status: BatteryStatus) -> String {
        if status.isCharging { return "bolt.fill" }
        if status.isACConnected { return "powerplug.fill" }
        return "battery.100percent"
    }
}
