import SwiftUI
import Charts
import WidgetKit
import BatteryKit
import WattlyKit

struct LargeDashboardView: View {
    let entry: BatteryEntry

    var body: some View {
        if let status = entry.status {
            VStack(alignment: .leading, spacing: 0) {
                headerSection(status)

                Spacer().frame(height: 12)

                // Sparkline row
                HStack(spacing: 10) {
                    sparklineCard("Health", color: .green, unit: "%", minSpan: 8) { $0.healthPercent }
                    sparklineCard("Cycles", color: .blue, unit: "", minSpan: 20) { Double($0.cycleCount) }
                    sparklineCard("Capacity", color: .teal, unit: "mAh", minSpan: 500) { Double($0.maxCapacity) }
                }
                .frame(maxHeight: .infinity)

                Spacer().frame(height: 10)

                bottomMetrics(status)
            }
            .containerBackground(for: .widget) {
                WidgetGradientBackground(tint: WidgetColors.batteryLevel(status.currentPercent))
            }
        } else {
            WidgetNoDataView()
                .containerBackground(for: .widget) {
                    WidgetGradientBackground()
                }
        }
    }

    // MARK: - Header

    private func headerSection(_ status: BatteryStatus) -> some View {
        HStack(spacing: 12) {
            WidgetRingGauge(
                percent: status.currentPercent,
                color: WidgetColors.batteryLevel(status.currentPercent),
                lineWidth: 4,
                showUnit: false,
                fontSize: 14
            )
            .frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Circle()
                        .fill(WidgetColors.statusDot(status))
                        .frame(width: 5, height: 5)
                    Text(WidgetColors.statusLabel(status))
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
    private func sparklineCard(_ title: String, color: Color, unit: String, minSpan: Double, value: @escaping (BatterySample) -> Double) -> some View {
        let samples = entry.trend
        VStack(alignment: .leading, spacing: 4) {
            Text(widgetL(title).uppercased())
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

            WidgetSparkline(
                samples: samples,
                color: color,
                value: value,
                minSpan: minSpan
            )
            .frame(maxHeight: .infinity)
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
                icon: "gauge.with.needle.fill",
                value: systemWatts(status),
                color: .orange
            )
            Spacer()
            metricPill(
                icon: "bolt.fill",
                value: String(format: "%.1fV", status.voltage),
                color: .purple
            )
            Spacer()
            metricPill(
                icon: "clock.fill",
                value: timeLeft(status),
                color: .indigo
            )
        }
    }

    private func systemWatts(_ status: BatteryStatus) -> String {
        let flow = PowerFlowData.from(status)
        return flow.systemWattsKnown ? String(format: "%.1fW", flow.systemWatts) : "--"
    }

    private func timeLeft(_ status: BatteryStatus) -> String {
        if let m = status.timeToFull, m > 0 { return WidgetFormat.minutes(m) }
        if let m = status.timeToEmpty, m > 0 { return WidgetFormat.minutes(m) }
        return "--"
    }

    private func metricPill(icon: String, value: String, color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 10))
                .foregroundStyle(color.opacity(0.7))
            Text(value)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}
