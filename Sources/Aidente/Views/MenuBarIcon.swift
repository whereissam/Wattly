import SwiftUI
import os

private let logger = Logger(subsystem: "com.aidente.app", category: "MenuBarIcon")

/// Dynamic menu bar icon showing battery state.
/// Optionally displays percent and/or wattage text next to the icon.
struct MenuBarIcon: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        let percent = viewModel.batteryStatus?.currentPercent ?? 0
        let isCharging = viewModel.batteryStatus?.isCharging ?? false
        let limitActive = viewModel.controlState?.isActive ?? false
        let heatActive = viewModel.controlState?.isHeatProtectionActive ?? false
        let icon = iconName(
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

        HStack(spacing: 2) {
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

    private func iconName(percent: Int, isCharging: Bool, limitActive: Bool, heatActive: Bool) -> String {
        if heatActive {
            return "thermometer.sun.fill"
        }

        if isCharging {
            return "battery.100percent.bolt"
        }

        if limitActive {
            return "battery.75percent.circle"
        }

        switch percent {
        case 0..<13: return "battery.0percent"
        case 13..<38: return "battery.25percent"
        case 38..<63: return "battery.50percent"
        case 63..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}
