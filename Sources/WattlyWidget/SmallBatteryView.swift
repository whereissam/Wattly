import SwiftUI
import WidgetKit
import BatteryKit

struct SmallBatteryView: View {
    let entry: BatteryEntry

    var body: some View {
        if let status = entry.status {
            VStack(spacing: 0) {
                WidgetRingGauge(
                    percent: status.currentPercent,
                    color: WidgetColors.batteryLevel(status.currentPercent),
                    lineWidth: 6,
                    icon: WidgetColors.chargingIcon(status)
                )
                .frame(width: 72, height: 72)

                Spacer().frame(height: 8)

                // Status pill
                HStack(spacing: 4) {
                    Circle()
                        .fill(WidgetColors.statusDot(status))
                        .frame(width: 5, height: 5)
                    Text(WidgetColors.statusLabel(status))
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
                WidgetGradientBackground(tint: WidgetColors.batteryLevel(status.currentPercent))
            }
        } else {
            WidgetNoDataView()
                .containerBackground(for: .widget) {
                    WidgetGradientBackground()
                }
        }
    }
}
