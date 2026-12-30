import SwiftUI
import WidgetKit
import BatteryKit
import WattlyKit

struct ChargeStatusWidgetView: View {
    let entry: BatteryEntry
    let family: WidgetFamily

    private var shared: WidgetSharedState? { entry.sharedState }
    private var percent: Int { entry.status?.currentPercent ?? 0 }
    private var limit: Int? { shared?.chargeControlEnabled == true ? shared?.chargeLimitPercent : nil }

    var body: some View {
        if family == .systemMedium {
            HStack(spacing: 12) {
                column(large: true)
                WidgetPanel(label: "CHARGE") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(percent)%")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        WidgetLimitBar(percent: percent, limit: limit, height: 6)
                        indicators
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                column(large: false)
                WidgetLimitBar(percent: percent, limit: limit, height: 5)
            }
        }
    }

    private func column(large: Bool) -> some View {
        WidgetValueColumn(
            icon: "bolt.batteryblock.fill", title: "Charge Status", tint: statusColor,
            value: chargeStatusLabel, valueColor: statusColor == .secondary ? .primary : statusColor,
            caption: limit.map { String(localized: "Limit \($0)%") } ?? String(localized: "Charge control off"),
            large: large)
    }

    @ViewBuilder
    private var indicators: some View {
        if shared?.isHeatProtectionActive == true {
            Label("Heat protection active", systemImage: "thermometer.sun.fill")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.red)
        } else if shared?.confidenceDegraded == true {
            Label("Confidence degraded", systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.yellow)
        }
    }

    private var statusColor: Color {
        if shared?.isHeatProtectionActive == true { return .red }
        if shared?.topUpActive == true { return .green }
        if shared?.isDischarging == true { return .orange }
        if entry.status?.isCharging == true { return .green }
        return .secondary
    }

    private var chargeStatusLabel: String {
        if shared?.isHeatProtectionActive == true { return String(localized: "Paused (Heat)") }
        if shared?.topUpActive == true { return String(localized: "Topping up") }
        if shared?.isDischarging == true { return String(localized: "Discharging") }
        if shared?.isInhibiting == true { return String(localized: "Limit Reached") }
        if entry.status?.isCharging == true { return String(localized: "Charging") }
        if entry.status?.isACConnected == true { return String(localized: "On AC Power") }
        return String(localized: "On Battery")
    }
}
