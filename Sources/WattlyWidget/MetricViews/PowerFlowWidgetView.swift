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

    // Medium: one row per path power takes (source → watts → destination).
    // Lines and icons only, no filled bands: on the desktop macOS drains the
    // colour out of widgets, and a filled band turned into a grey slab.
    private func mediumLayout(_ data: PowerFlowData) -> some View {
        let rows = flowRows(data)
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                WidgetSectionHeader(icon: "arrow.left.arrow.right", title: "Power Flow", iconColor: .teal)
                Spacer()
                Text(directionLabel(data))
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            VStack(spacing: rows.count > 1 ? 10 : 0) {
                ForEach(rows.indices, id: \.self) { i in
                    flowRow(rows[i], large: rows.count == 1)
                }
            }
            Spacer(minLength: 4)
            if let footer = footer(data) {
                Text(footer)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
    }

    private struct FlowRow {
        let from: Node
        let to: Node
        let watts: Double?
        let color: Color
    }

    private struct Node {
        let icon: String
        let name: String
        let color: Color
        static let adapter = Node(icon: "powerplug.fill", name: "AC", color: .blue)
        static let battery = Node(icon: "minus.plus.batteryblock.fill", name: "Battery", color: .orange)
        static let chargingBattery = Node(icon: "battery.100percent.bolt", name: "Battery", color: .green)
        static let mac = Node(icon: "laptopcomputer", name: "System", color: .secondary)
    }

    private func flowRows(_ data: PowerFlowData) -> [FlowRow] {
        let system: Double? = data.systemWattsKnown ? data.systemWatts : nil
        switch data.direction {
        case .idle:
            return [FlowRow(from: .adapter, to: .mac, watts: system, color: .blue)]
        case .discharging:
            return [FlowRow(from: .battery, to: .mac, watts: system ?? data.batteryWatts, color: .orange)]
        case .charging:
            return [FlowRow(from: .adapter, to: .mac, watts: system, color: .blue),
                    FlowRow(from: .adapter, to: .chargingBattery, watts: data.batteryWatts, color: .green)]
        case .supplementing:
            return [FlowRow(from: .adapter, to: .mac, watts: data.adapterWatts, color: .blue),
                    FlowRow(from: .battery, to: .mac, watts: data.batteryWatts, color: .orange)]
        }
    }

    /// Line, watts and arrow sit on the icons' centre line; the watts break
    /// the line instead of floating above it. Node names hang below the
    /// icons without moving that centre line.
    private func flowRow(_ row: FlowRow, large: Bool) -> some View {
        HStack(alignment: .iconCenter, spacing: 6) {
            node(row.from, large: large)
            HStack(spacing: 6) {
                if let watts = row.watts {
                    Capsule().fill(row.color.opacity(0.5)).frame(height: 2)
                    Text(String(format: "%.1f W", watts))
                        .font(.system(size: large ? 15 : 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                }
                HStack(spacing: 0) {
                    Capsule().fill(row.color.opacity(0.5)).frame(height: 2)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(row.color)
                        .padding(.leading, -3)
                }
            }
            .frame(maxWidth: .infinity)
            .alignmentGuide(.iconCenter) { $0[VerticalAlignment.center] }
            node(row.to, large: large)
        }
    }

    private func node(_ n: Node, large: Bool) -> some View {
        VStack(spacing: 3) {
            Image(systemName: n.icon)
                .font(.system(size: large ? 18 : 13, weight: .semibold))
                .foregroundStyle(n.color)
                .frame(width: large ? 38 : 28, height: large ? 38 : 28)
                .background(n.color.opacity(0.14), in: RoundedRectangle(cornerRadius: large ? 10 : 8, style: .continuous))
                .alignmentGuide(.iconCenter) { $0[VerticalAlignment.center] }
            if large {
                Text(widgetL(n.name))
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func footer(_ data: PowerFlowData) -> String? {
        guard let status = entry.status else { return nil }
        if status.isACConnected, let rated = data.adapterRatedWatts {
            return String(localized: "Battery \(status.currentPercent)%") + " · " + String(localized: "\(Int(rated.rounded())) W adapter")
        }
        if let tte = status.timeToEmpty, tte > 0 {
            return String(localized: "Battery \(status.currentPercent)%") + " · " + String(localized: "\(WidgetFormat.minutes(tte)) remaining")
        }
        return String(localized: "Battery \(status.currentPercent)%")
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

private extension VerticalAlignment {
    private enum IconCenter: AlignmentID {
        static func defaultValue(in d: ViewDimensions) -> CGFloat { d[VerticalAlignment.center] }
    }
    /// The centre of a flow row's node icons.
    static let iconCenter = VerticalAlignment(IconCenter.self)
}
