import SwiftUI
import WidgetKit
import BatteryKit
import WattlyKit

struct MaxCapacityWidgetView: View {
    let entry: BatteryEntry
    let family: WidgetFamily

    var body: some View {
        if family == .systemMedium {
            HStack(spacing: 12) {
                column(large: true)
                WidgetPanel(label: "TREND") {
                    WidgetLineChart(samples: entry.trend, color: .teal, minSpan: 500) { Double($0.maxCapacity) }
                }
            }
        } else {
            column(large: false)
        }
    }

    private func column(large: Bool) -> some View {
        let wear = entry.status.map { max(0, 100.0 - $0.healthPercent) }
        return WidgetValueColumn(
            icon: "battery.100percent.bolt", title: "Maximum Capacity", tint: .teal,
            value: entry.status.map { $0.maxCapacity.formatted() } ?? "--", unit: "mAh",
            caption: wear.map { String(localized: "Wear \(String(format: "%.1f%%", $0))") },
            captionColor: (wear ?? 0) > 20 ? .orange : .secondary,
            detail: entry.status.map { String(localized: "Design: \($0.designCapacity) mAh") },
            large: large)
    }
}
