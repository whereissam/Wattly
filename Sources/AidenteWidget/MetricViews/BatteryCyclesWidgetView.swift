import SwiftUI
import WidgetKit
import BatteryKit
import AidenteKit

struct BatteryCyclesWidgetView: View {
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
            Label("Cycles", systemImage: "arrow.triangle.2.circlepath")
                .font(.caption2)
                .foregroundStyle(.secondary)

            Text("\(entry.status?.cycleCount ?? 0)")
                .font(.system(.title2, design: .rounded, weight: .semibold))
                .monospacedDigit()

            Text("of ~1000")
                .font(.caption2)
                .foregroundStyle(.secondary)

            if let delta = entry.cyclesDelta30 {
                Text(String(format: "%+d/30d", delta))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var mediumLayout: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Battery Cycles", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text("\(entry.status?.cycleCount ?? 0)")
                    .font(.system(.title, design: .rounded, weight: .semibold))
                    .monospacedDigit()

                Text("of ~1000 recommended")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if let delta = entry.cyclesDelta30 {
                    Text(String(format: "%+d in 30 days", delta))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            WidgetSparkline(
                samples: entry.samples,
                color: .blue,
                value: { Double($0.cycleCount) }
            )
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 4)
    }
}
