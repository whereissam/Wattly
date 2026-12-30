import SwiftUI
import WidgetKit
import WattlyKit

struct MediumHealthView: View {
    let entry: BatteryEntry

    var body: some View {
        HStack(spacing: 16) {
            // Left: health info
            VStack(alignment: .leading, spacing: 0) {
                WidgetSectionHeader(icon: "heart.fill", title: "Battery Health", iconColor: .pink)

                Spacer().frame(height: 6)

                if let status = entry.status {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(String(format: "%.1f", status.healthPercent))
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("%")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    Spacer().frame(height: 4)

                    // Capacity bar
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(healthColor.opacity(0.15))
                            RoundedRectangle(cornerRadius: 2)
                                .fill(healthColor)
                                .frame(width: geo.size.width * min(status.healthPercent, 100) / 100)
                        }
                    }
                    .frame(height: 4)

                    Spacer().frame(height: 6)

                    Text("\(status.maxCapacity) / \(status.designCapacity) mAh")
                        .font(.system(size: 10, design: .rounded))
                        .foregroundStyle(.tertiary)

                } else {
                    Text("--%")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundStyle(.quaternary)
                }

                Spacer()

                // Delta badges
                HStack(spacing: 6) {
                    if let delta = entry.healthDelta30 {
                        WidgetDeltaTag(
                            text: String(format: "%+.2f%%", delta),
                            color: delta < 0 ? .red : delta > 0 ? .green : .secondary
                        )
                    }
                    if let cycles = entry.cyclesDelta30 {
                        WidgetDeltaTag(
                            text: String(format: String(localized: "%+d cyc"), cycles),
                            color: .blue
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Right: sparkline
            VStack(alignment: .trailing, spacing: 4) {
                Text("30 DAYS")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .tracking(0.5)

                healthSparkline
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity)
        }
        .containerBackground(for: .widget) {
            WidgetGradientBackground(tint: healthColor)
        }
    }

    private var healthSparkline: some View {
        WidgetSparkline(
            samples: entry.samples,
            color: healthColor,
            value: { $0.healthPercent },
            showArea: true
        )
    }

    private var healthColor: Color {
        guard let hp = entry.status?.healthPercent else { return .secondary }
        return WidgetColors.health(hp)
    }
}
