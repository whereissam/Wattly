import SwiftUI
import os
import AidenteKit

private let logger = Logger(subsystem: BundleIDs.app, category: "MenuBarIcon")

// MARK: - Icon Style

enum MenuBarIconStyle: String, CaseIterable, Identifiable {
    case batteryLevel = "Battery Level"
    case batteryBolt = "Battery Bolt"
    case circle = "Circle"
    case leaf = "Leaf"

    var id: String { rawValue }

    /// SF Symbol name used in the style picker preview.
    var previewIcon: String {
        switch self {
        case .batteryLevel: return "battery.75percent"
        case .batteryBolt: return "battery.100percent.bolt"
        case .circle: return "circle.inset.filled"
        case .leaf: return "leaf.fill"
        }
    }

    /// SF Symbol name for the given battery state.
    func iconName(percent: Int, isCharging: Bool, limitActive: Bool, heatActive: Bool) -> String {
        if heatActive { return "thermometer.sun.fill" }

        switch self {
        case .batteryLevel:
            if isCharging { return "battery.100percent.bolt" }
            if limitActive { return "battery.75percent.circle" }
            switch percent {
            case 0..<13: return "battery.0percent"
            case 13..<38: return "battery.25percent"
            case 38..<63: return "battery.50percent"
            case 63..<88: return "battery.75percent"
            default: return "battery.100percent"
            }

        case .batteryBolt:
            if isCharging { return "battery.100percent.bolt" }
            if limitActive { return "bolt.slash.fill" }
            return "bolt.fill"

        case .circle:
            if isCharging { return "circle.circle.fill" }
            if limitActive { return "circle.inset.filled" }
            switch percent {
            case 0..<25: return "circle.bottomhalf.filled"
            case 25..<75: return "circle.lefthalf.filled"
            default: return "circle.fill"
            }

        case .leaf:
            if isCharging { return "leaf.arrow.circlepath" }
            if limitActive { return "leaf.circle.fill" }
            return "leaf.fill"
        }
    }
}

// MARK: - Menu Bar Icon

/// Dynamic menu bar icon showing battery state.
/// Optionally displays percent and/or wattage text next to the icon.
struct MenuBarIcon: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        let percent = viewModel.batteryStatus?.currentPercent ?? 0
        let isCharging = viewModel.batteryStatus?.isCharging ?? false
        let limitActive = viewModel.controlState?.isActive ?? false
        let heatActive = viewModel.controlState?.isHeatProtectionActive ?? false
        let style = viewModel.resolvedIconStyle
        let icon = iconName(
            style: style,
            percent: percent,
            isCharging: isCharging,
            limitActive: limitActive,
            heatActive: heatActive
        )

        let _ = logger.debug("""
            MenuBarIcon.body evaluated — \
            batteryStatus=\(viewModel.batteryStatus != nil ? "loaded" : "nil", privacy: .public), \
            percent=\(percent), isCharging=\(isCharging), \
            limitActive=\(limitActive), heatActive=\(heatActive), \
            icon=\(icon, privacy: .public), \
            showPercent=\(viewModel.showPercentInMenuBar), \
            showWatts=\(viewModel.showWattsInMenuBar)
            """)

        HStack(spacing: viewModel.menuBarItemSpacing) {
            Image(systemName: icon)
            .font(.system(size: 14))

            if viewModel.showPercentInMenuBar {
                if viewModel.showHardwarePercent,
                   let raw = viewModel.batteryStatus?.rawPercent, raw != percent {
                    Text("\(percent)%(\(raw)%)")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                } else {
                    Text("\(percent)%")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                }
            }

            if viewModel.showWattsInMenuBar, let watts = viewModel.currentWatts {
                Text(String(format: "%.0fW", watts))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
            }
        }
    }

    private func iconName(
        style: MenuBarIconStyle,
        percent: Int,
        isCharging: Bool,
        limitActive: Bool,
        heatActive: Bool
    ) -> String {
        style.iconName(percent: percent, isCharging: isCharging, limitActive: limitActive, heatActive: heatActive)
    }
}
