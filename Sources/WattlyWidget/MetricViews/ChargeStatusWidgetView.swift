import SwiftUI
import WidgetKit
import BatteryKit
import WattlyKit

struct ChargeStatusWidgetView: View {
    let entry: BatteryEntry
    let family: WidgetFamily

    var body: some View {
        switch family {
        case .systemMedium:
            mediumLayout
        default:
            smallLayout
        }
    }

    private var smallLayout: some View {
        VStack(spacing: 6) {
            Image(systemName: "bolt.batteryblock")
                .font(.title2)
                .foregroundStyle(statusColor)

            Text(chargeStatusLabel)
                .font(.system(.callout, design: .rounded, weight: .medium))
                .lineLimit(2)
                .multilineTextAlignment(.center)

            if let desc = entry.sharedState?.controlStateDescription {
                Text(desc)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }

            indicators
        }
    }

    private var mediumLayout: some View {
        HStack(spacing: 16) {
            Image(systemName: "bolt.batteryblock")
                .font(.largeTitle)
                .foregroundStyle(statusColor)

            VStack(alignment: .leading, spacing: 6) {
                Text("Charge Status")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text(chargeStatusLabel)
                    .font(.system(.title3, design: .rounded, weight: .medium))

                if let desc = entry.sharedState?.controlStateDescription {
                    Text(desc)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                indicators
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 4)
    }

    @ViewBuilder
    private var indicators: some View {
        if entry.sharedState?.confidenceDegraded == true {
            Label("Confidence degraded", systemImage: "exclamationmark.triangle.fill")
                .font(.caption2)
                .foregroundStyle(.yellow)
        }
        if entry.sharedState?.isHeatProtectionActive == true {
            Label("Heat protection active", systemImage: "thermometer.sun.fill")
                .font(.caption2)
                .foregroundStyle(.red)
        }
    }

    private var statusColor: Color {
        if entry.sharedState?.isHeatProtectionActive == true { return .red }
        if entry.status?.isCharging == true { return .green }
        return .secondary
    }

    private var chargeStatusLabel: String {
        if entry.sharedState?.isHeatProtectionActive == true {
            return String(localized: "Paused (Heat)")
        }
        if entry.sharedState?.isInhibiting == true {
            return String(localized: "Limit Reached")
        }
        if entry.status?.isCharging == true {
            return String(localized: "Charging")
        }
        if entry.status?.isACConnected == true {
            return String(localized: "On AC Power")
        }
        return String(localized: "On Battery")
    }
}
