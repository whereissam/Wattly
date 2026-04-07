import SwiftUI
import Charts
import WidgetKit
import BatteryKit
import AidenteKit

struct LargeDashboardView: View {
    let entry: BatteryEntry

    var body: some View {
        if let status = entry.status {
            VStack(alignment: .leading, spacing: 0) {
                // Header: battery level ring + status
                headerSection(status)

                Spacer().frame(height: 12)

                // Sparkline row
                HStack(spacing: 10) {
                    sparklineCard("Health", color: .green, unit: "%") { $0.healthPercent }
                    sparklineCard("Cycles", color: .blue, unit: "") { Double($0.cycleCount) }
                    sparklineCard("Capacity", color: .teal, unit: "mAh") { Double($0.maxCapacity) }
                }
                .frame(maxHeight: .infinity)

                Spacer().frame(height: 10)

                // Bottom metric row
                bottomMetrics(status)
            }
            .containerBackground(for: .widget) {
                Color.clear
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "battery.0percent")
                    .font(.system(size: 32))
                    .foregroundStyle(.quaternary)
                Text("No Battery Data")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .containerBackground(for: .widget) {
                Color.clear
            }
        }
    }

    // MARK: - Header

    private func headerSection(_ status: BatteryStatus) -> some View {
        HStack(spacing: 12) {
            // Mini ring gauge
            ZStack {
                Circle()
                    .stroke(gaugeColor(status).opacity(0.12), lineWidth: 4)
                Circle()
                    .trim(from: 0, to: Double(status.currentPercent) / 100.0)
                    .stroke(gaugeColor(status), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(status.currentPercent)")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            .frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Circle()
                        .fill(status.isCharging ? .green : status.isACConnected ? .yellow : .secondary)
                        .frame(width: 5, height: 5)
                    Text(status.isCharging ? "Charging" : status.isACConnected ? "On AC" : "On Battery")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                if let shared = entry.sharedState, shared.chargeControlEnabled {
                    Text("Limit \(shared.chargeLimitPercent)%")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.blue.opacity(0.8))
                }
            }

            Spacer()

            if let watts = status.adapterWatts, status.isACConnected {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(String(format: "%.0fW", watts))
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    if let name = status.adapterName, !name.isEmpty {
                        Text(name)
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    // MARK: - Sparkline Cards

    @ViewBuilder
    private func sparklineCard(_ title: String, color: Color, unit: String, value: @escaping (BatterySample) -> Double) -> some View {
        let samples = entry.samples
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(.tertiary)
                .tracking(0.3)

            if let last = samples.last {
                let v = value(last)
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text(unit == "%" ? String(format: "%.1f", v) : String(format: "%.0f", v))
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                    if !unit.isEmpty {
                        Text(unit)
                            .font(.system(size: 8, weight: .medium))
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            if samples.count >= 2 {
                Chart(samples, id: \.date) { sample in
                    AreaMark(
                        x: .value("Date", sample.date),
                        y: .value(title, value(sample))
                    )
                    .foregroundStyle(
                        .linearGradient(
                            colors: [color.opacity(0.2), color.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    LineMark(
                        x: .value("Date", sample.date),
                        y: .value(title, value(sample))
                    )
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round))
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(maxHeight: .infinity)
            } else {
                RoundedRectangle(cornerRadius: 4)
                    .fill(color.opacity(0.06))
                    .frame(maxHeight: .infinity)
                    .overlay {
                        Text("--")
                            .font(.system(size: 10))
                            .foregroundStyle(.quaternary)
                    }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Bottom Metrics

    private func bottomMetrics(_ status: BatteryStatus) -> some View {
        HStack(spacing: 0) {
            metricPill(
                icon: "thermometer.medium",
                value: String(format: "%.1f\u{00B0}", status.temperature),
                color: status.temperature > 35 ? .orange : .secondary
            )
            Spacer()
            metricPill(
                icon: "arrow.triangle.2.circlepath",
                value: "\(status.cycleCount)",
                color: .blue
            )
            Spacer()
            metricPill(
                icon: "bolt.fill",
                value: String(format: "%.1fV", status.voltage),
                color: .purple
            )
            Spacer()
            metricPill(
                icon: "battery.100percent",
                value: "\(status.maxCapacity)",
                color: .teal
            )
        }
    }

    private func metricPill(icon: String, value: String, color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 8))
                .foregroundStyle(color.opacity(0.7))
            Text(value)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    private func gaugeColor(_ status: BatteryStatus) -> Color {
        if status.currentPercent <= 20 { return .red }
        if status.currentPercent <= 40 { return .orange }
        return .green
    }
}
