import SwiftUI

/// Dynamic menu bar icon showing battery state.
struct MenuBarIcon: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        let percent = viewModel.batteryStatus?.currentPercent ?? 0
        let isCharging = viewModel.batteryStatus?.isCharging ?? false
        let limitActive = viewModel.controlState?.isActive ?? false

        Image(systemName: iconName(percent: percent, isCharging: isCharging, limitActive: limitActive))
            .symbolRenderingMode(.hierarchical)
    }

    private func iconName(percent: Int, isCharging: Bool, limitActive: Bool) -> String {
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
