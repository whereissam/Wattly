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
            WidgetNoDataView()
        }
    }

    private func smallLayout(_ status: BatteryStatus) -> some View {
        VStack(spacing: 0) {
            WidgetRingGauge(
                percent: status.currentPercent,
                color: gaugeColor(status),
                lineWidth: 5,
                icon: WidgetColors.chargingIcon(status)
            )
            .frame(width: 68, height: 68)

            Spacer().frame(height: 6)

            HStack(spacing: 4) {
                Circle()
                    .fill(WidgetColors.statusDot(status))
                    .frame(width: 4, height: 4)
                Text(widgetL(status.powerSourceDescription))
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
            WidgetRingGauge(
                percent: status.currentPercent,
                color: gaugeColor(status),
                lineWidth: 6,
                icon: WidgetColors.chargingIcon(status)
            )
            .frame(width: 80, height: 80)

            VStack(alignment: .leading, spacing: 6) {
                WidgetSectionHeader(icon: "battery.100percent", title: "Battery Level")

                HStack(spacing: 4) {
                    Circle()
                        .fill(WidgetColors.statusDot(status))
                        .frame(width: 5, height: 5)
                    Text(widgetL(status.powerSourceDescription))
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
                    WidgetDeltaTag(text: String(localized: "\(WidgetFormat.minutes(ttf)) until full"), color: .green)
                } else if let tte = status.timeToEmpty, tte > 0 {
                    WidgetDeltaTag(text: String(localized: "\(WidgetFormat.minutes(tte)) remaining"), color: .orange)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func gaugeColor(_ status: BatteryStatus) -> Color {
        WidgetColors.batteryLevel(status.currentPercent)
    }
}
