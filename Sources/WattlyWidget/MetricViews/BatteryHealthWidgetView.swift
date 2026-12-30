import SwiftUI
import WidgetKit
import BatteryKit
import WattlyKit

struct BatteryHealthWidgetView: View {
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
        VStack(alignment: .leading, spacing: 0) {
            WidgetSectionHeader(icon: "heart.fill", title: "Health", iconColor: .pink)

            Spacer().frame(height: 6)

            if let status = entry.status {
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text(String(format: "%.1f", status.healthPercent))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("%")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                Spacer().frame(height: 4)

                // Health bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(healthColor.opacity(0.12))
                        RoundedRectangle(cornerRadius: 2)
                            .fill(healthColor)
                            .frame(width: geo.size.width * min(status.healthPercent, 100) / 100)
                    }
                }
                .frame(height: 4)
            } else {
                Text("--%")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(.quaternary)
            }

            Spacer()

            if let delta = entry.healthDelta30 {
                WidgetDeltaTag(
                    text: String(format: "%+.2f%%", delta),
                    color: delta < 0 ? .red : delta > 0 ? .green : .secondary
                )
            }
        }
    }

    private var mediumLayout: some View {
        HStack(spacing: 16) {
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

                    Text("\(status.maxCapacity) / \(status.designCapacity) mAh")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                } else {
                    Text("--%")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundStyle(.quaternary)
                }

                Spacer()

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

            VStack(alignment: .trailing, spacing: 4) {
                Text("30 DAYS")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .tracking(0.5)

                WidgetSparkline(
                    samples: entry.samples,
                    color: .green,
                    value: { $0.healthPercent },
                    showArea: true
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var healthColor: Color {
        guard let hp = entry.status?.healthPercent else { return .secondary }
        return WidgetColors.health(hp)
    }
}
