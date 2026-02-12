import SwiftUI
import WidgetKit
import BatteryKit
import AidenteKit

struct MaxCapacityWidgetView: View {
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
        VStack(alignment: .leading, spacing: 4) {
            Label("Max Capacity", systemImage: "battery.100percent.bolt")
                .font(.caption2)
                .foregroundStyle(.secondary)

            if let status = entry.status {
                Text("\(status.maxCapacity)")
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                Text("mAh")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                let wear = max(0, 100.0 - status.healthPercent)
                Text(String(format: "%.1f%% wear", wear))
                    .font(.caption2)
                    .foregroundStyle(wear > 20 ? .orange : .secondary)
            } else {
                Text("-- mAh")
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var mediumLayout: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Maximum Capacity", systemImage: "battery.100percent.bolt")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let status = entry.status {
                    Text("\(status.maxCapacity) mAh")
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .monospacedDigit()

                    Text("Design: \(status.designCapacity) mAh")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    let wear = max(0, 100.0 - status.healthPercent)
                    Text(String(format: "%.1f%% wear", wear))
                        .font(.caption)
                        .foregroundStyle(wear > 20 ? .orange : .secondary)
                } else {
                    Text("-- mAh")
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            WidgetSparkline(
                samples: entry.samples,
                color: .mint,
                value: { Double($0.maxCapacity) }
            )
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 4)
    }
}
