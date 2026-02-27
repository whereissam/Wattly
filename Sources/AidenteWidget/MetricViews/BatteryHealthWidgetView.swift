import SwiftUI
import WidgetKit
import BatteryKit
import AidenteKit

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
        VStack(alignment: .leading, spacing: 4) {
            Label("Battery Health", systemImage: "heart.fill")
                .font(.caption2)
                .foregroundStyle(.secondary)

            if let status = entry.status {
                Text(String(format: "%.1f%%", status.healthPercent))
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                    .monospacedDigit()

                ProgressView(value: min(status.healthPercent, 100), total: 100)
                    .tint(healthColor)
            } else {
                Text("--%")
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                    .foregroundStyle(.secondary)
            }

            if let delta = entry.healthDelta30 {
                Text(String(format: "%+.2f%%/30d", delta))
                    .font(.caption2)
                    .foregroundStyle(delta < 0 ? .red : delta > 0 ? .green : .secondary)
            }
        }
    }

    private var mediumLayout: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Battery Health", systemImage: "heart.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let status = entry.status {
                    Text(String(format: "%.1f%%", status.healthPercent))
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .monospacedDigit()

                    Text("\(status.maxCapacity) / \(status.designCapacity) mAh")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text("--%")
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .foregroundStyle(.secondary)
                }

                if let delta = entry.healthDelta30 {
                    Text(String(format: "%+.2f%% / 30d", delta))
                        .font(.caption2)
                        .foregroundStyle(delta < 0 ? .red : delta > 0 ? .green : .secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            WidgetSparkline(
                samples: entry.samples,
                color: .green,
                value: { $0.healthPercent },
                showArea: true
            )
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 4)
    }

    private var healthColor: Color {
        guard let hp = entry.status?.healthPercent else { return .secondary }
        switch hp {
        case ..<70: return .red
        case ..<85: return .yellow
        default: return .green
        }
    }
}
