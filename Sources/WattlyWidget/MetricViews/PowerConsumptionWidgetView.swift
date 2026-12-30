import SwiftUI
import WidgetKit
import BatteryKit
import WattlyKit

struct PowerConsumptionWidgetView: View {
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
            Image(systemName: "gauge.with.needle.fill")
                .font(.title2)
                .foregroundStyle(.orange)

            if let status = entry.status {
                let flow = PowerFlowData.from(status)
                Text((flow.systemWattsKnown ? String(format: "%.1fW", flow.systemWatts) : "—"))
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                    .monospacedDigit()

                Text("System draw")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text("-- W")
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var mediumLayout: some View {
        HStack(spacing: 16) {
            Image(systemName: "gauge.with.needle.fill")
                .font(.largeTitle)
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 6) {
                Text("Power Consumption")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let status = entry.status {
                    let flow = PowerFlowData.from(status)
                    Text((flow.systemWattsKnown ? String(format: "%.1f W", flow.systemWatts) : "—"))
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .monospacedDigit()

                    Text("System draw")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text(String(format: "%.2fV / %.0f mA", status.voltage, status.amperage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("-- W")
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 4)
    }
}
