import SwiftUI
import WidgetKit
import BatteryKit
import WattlyKit

struct PowerConsumptionWidgetView: View {
    let entry: BatteryEntry
    let family: WidgetFamily

    var body: some View {
        if family == .systemMedium {
            HStack(spacing: 12) {
                column(large: true)
                WidgetPanel(label: "24 HOURS") {
                    WidgetLineChart(live: entry.live, color: .orange, minSpan: 2) { $0.watts }
                }
            }
        } else {
            column(large: false)
        }
    }

    private func column(large: Bool) -> some View {
        WidgetValueColumn(
            icon: "gauge.with.needle.fill", title: "Power Consumption", tint: .orange,
            value: watts.map { String(format: "%.1f", $0) } ?? "--", unit: "W",
            caption: String(localized: "System draw"),
            detail: average, large: large)
    }

    private var watts: Double? {
        guard let status = entry.status else { return nil }
        let flow = PowerFlowData.from(status)
        return flow.systemWattsKnown ? flow.systemWatts : nil
    }

    private var average: String? {
        let w = entry.live.compactMap(\.watts)
        guard w.count >= 2 else { return nil }
        let avg = w.reduce(0, +) / Double(w.count)
        return String(localized: "24h average \(String(format: "%.1f W", avg))")
    }
}
