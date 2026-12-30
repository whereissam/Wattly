import SwiftUI
import WidgetKit
import BatteryKit
import WattlyKit

struct PowerFlowWidgetView: View {
    let entry: BatteryEntry
    let family: WidgetFamily

    var body: some View {
        if let status = entry.status {
            let data = PowerFlowData.from(status)
            switch family {
            case .systemMedium:
                mediumLayout(data)
            default:
                smallLayout(data)
            }
        } else {
            noDataView
        }
    }

    // Small: simplified source → dest with watt label
    private func smallLayout(_ data: PowerFlowData) -> some View {
        VStack(spacing: 6) {
            Label("Power Flow", systemImage: "arrow.left.arrow.right")
                .font(.caption2)
                .foregroundStyle(.teal)

            HStack(spacing: 8) {
                sourceIcon(data)
                Image(systemName: "arrow.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                destIcon(data)
            }

            Text((data.systemWattsKnown ? String(format: "%.1fW", data.systemWatts) : "—"))
                .font(.system(.title3, design: .rounded, weight: .semibold))
                .monospacedDigit()

            Text(directionLabel(data))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // Medium: full static Sankey diagram
    private func mediumLayout(_ data: PowerFlowData) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Power Flow", systemImage: "arrow.left.arrow.right")
                .font(.caption)
                .foregroundStyle(.teal)

            StaticPowerFlowView(data: data)
                .frame(maxWidth: .infinity)
                .frame(height: 80)
        }
        .padding(.horizontal, 4)
    }

    private var noDataView: some View {
        VStack(spacing: 4) {
            Image(systemName: "arrow.left.arrow.right")
                .font(.title)
                .foregroundStyle(.secondary)
            Text("No Data")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func sourceIcon(_ data: PowerFlowData) -> some View {
        switch data.direction {
        case .idle, .charging:
            Image(systemName: "bolt.fill")
                .font(.title3)
                .foregroundStyle(.blue)
        case .discharging:
            Image(systemName: "minus.plus.batteryblock.fill")
                .font(.title3)
                .foregroundStyle(.orange)
        case .supplementing:
            HStack(spacing: 2) {
                Image(systemName: "bolt.fill")
                    .font(.caption)
                    .foregroundStyle(.blue)
                Image(systemName: "plus")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Image(systemName: "minus.plus.batteryblock.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    @ViewBuilder
    private func destIcon(_ data: PowerFlowData) -> some View {
        switch data.direction {
        case .charging:
            HStack(spacing: 2) {
                Image(systemName: "battery.100percent.bolt")
                    .font(.caption)
                    .foregroundStyle(.green)
                Image(systemName: "plus")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Image(systemName: "laptopcomputer")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        default:
            Image(systemName: "laptopcomputer")
                .font(.title3)
                .foregroundStyle(.secondary)
        }
    }

    private func directionLabel(_ data: PowerFlowData) -> String {
        switch data.direction {
        case .idle: return String(localized: "AC → System")
        case .discharging: return String(localized: "Battery → System")
        case .charging: return String(localized: "AC → Battery + System")
        case .supplementing: return String(localized: "AC + Battery → System")
        }
    }
}
