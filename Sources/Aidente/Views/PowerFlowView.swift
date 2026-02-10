import SwiftUI
import AidenteKit

/// Sankey-style power flow diagram showing energy paths between
/// adapter, battery, and system. Four layouts handle every scenario:
///   1. Idle / Charge-limit — adapter → system
///   2. Discharge — battery → system
///   3. Charging — adapter → battery + system (split)
///   4. Underpowered charger — adapter + battery → system (merge)
struct PowerFlowView: View {
    let data: PowerFlowData

    var body: some View {
        switch data.direction {
        case .idle:
            singleBand(
                sourceIcon: "bolt.fill",
                sourceColor: .blue,
                watts: data.systemWatts,
                destIcon: "laptopcomputer"
            )
        case .discharging:
            singleBand(
                sourceIcon: "minus.plus.batteryblock.fill",
                sourceColor: .orange,
                watts: data.batteryWatts,
                destIcon: "laptopcomputer"
            )
        case .charging:
            chargingSplit
        case .supplementing:
            supplementingMerge
        }
    }

    // MARK: - Case 1 & 2: Single Band

    /// One source → one destination.
    private func singleBand(
        sourceIcon: String,
        sourceColor: Color,
        watts: Double,
        destIcon: String
    ) -> some View {
        HStack(spacing: 8) {
            nodeIcon(sourceIcon, color: sourceColor)
            flowBand(watts: watts, color: sourceColor)
            nodeIcon(destIcon, color: .secondary)
        }
    }

    // MARK: - Case 3: Charging Split (adapter → battery + system)

    private var chargingSplit: some View {
        HStack(alignment: .center, spacing: 8) {
            // Source: adapter with total wattage
            VStack(spacing: 2) {
                nodeIcon("bolt.fill", color: .green)
                Text(String(format: "%.0fW", data.adapterWatts))
                    .scaledFont(size: 9, weight: .medium, design: .monospaced)
                    .lineLimit(1)
                    .foregroundStyle(.green)
            }
            .frame(width: 36)

            // Two destination bands
            VStack(spacing: 4) {
                HStack(spacing: 8) {
                    flowBand(watts: data.batteryWatts, color: .green)
                    nodeIcon("battery.100percent.bolt", color: .green, small: true)
                }
                HStack(spacing: 8) {
                    flowBand(watts: data.systemWatts, color: .green)
                    nodeIcon("laptopcomputer", color: .secondary, small: true)
                }
            }
        }
    }

    // MARK: - Case 4: Supplementing Merge (adapter + battery → system)

    private var supplementingMerge: some View {
        HStack(alignment: .center, spacing: 8) {
            // Two source bands
            VStack(spacing: 4) {
                HStack(spacing: 8) {
                    nodeIcon("bolt.fill", color: .blue, small: true)
                    flowBand(watts: data.adapterWatts, color: .blue)
                }
                HStack(spacing: 8) {
                    nodeIcon("minus.plus.batteryblock.fill", color: .orange, small: true)
                    flowBand(watts: data.batteryWatts, color: .orange)
                }
            }

            // Destination: system with total wattage
            VStack(spacing: 2) {
                nodeIcon("laptopcomputer", color: .secondary)
                Text(String(format: "%.0fW", data.systemWatts))
                    .scaledFont(size: 9, weight: .medium, design: .monospaced)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 36)
        }
    }

    // MARK: - Components

    private func nodeIcon(_ name: String, color: Color, small: Bool = false) -> some View {
        let size: CGFloat = small ? 13 : 16
        let frame: CGFloat = small ? 24 : 28
        return Image(systemName: name)
            .scaledFont(size: size, weight: .semibold)
            .foregroundStyle(color)
            .frame(width: frame, height: frame)
            .background(
                Circle().fill(color.opacity(0.1))
            )
    }

    private func flowBand(watts: Double, color: Color) -> some View {
        Text(String(format: "%.2f W", watts))
            .scaledFont(size: 12, weight: .medium, design: .monospaced)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(color.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(color.opacity(0.15), lineWidth: 1)
            )
    }
}
