import SwiftUI
import WidgetKit
import BatteryKit

struct PowerAdapterWidgetView: View {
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
            Image(systemName: "powerplug.fill")
                .font(.title2)
                .foregroundStyle(entry.status?.isACConnected == true ? .green : .secondary)

            if entry.status?.isACConnected == true {
                if let watts = entry.status?.adapterWatts {
                    Text(String(format: "%.0fW", watts))
                        .font(.system(.title2, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                }
                if let name = entry.status?.adapterName, !name.isEmpty {
                    Text(name)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                Text("No AC")
                    .font(.system(.callout, design: .rounded, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var mediumLayout: some View {
        HStack(spacing: 16) {
            Image(systemName: "powerplug.fill")
                .font(.largeTitle)
                .foregroundStyle(entry.status?.isACConnected == true ? .green : .secondary)

            VStack(alignment: .leading, spacing: 6) {
                Text("Power Adapter")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if entry.status?.isACConnected == true {
                    if let name = entry.status?.adapterName, !name.isEmpty {
                        Text(name)
                            .font(.callout)
                    }
                    if let watts = entry.status?.adapterWatts {
                        Text(String(format: "%.0fW", watts))
                            .font(.system(.title, design: .rounded, weight: .semibold))
                            .monospacedDigit()
                    }
                    if let v = entry.status?.adapterVoltage,
                       let a = entry.status?.adapterAmperage {
                        Text(String(format: "%.1fV / %.1fA", v, a))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("Not Connected")
                        .font(.system(.title3, design: .rounded, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 4)
    }
}
