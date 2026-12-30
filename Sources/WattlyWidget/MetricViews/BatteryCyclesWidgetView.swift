import SwiftUI
import WidgetKit
import BatteryKit
import WattlyKit

struct BatteryCyclesWidgetView: View {
    let entry: BatteryEntry
    let family: WidgetFamily

    var body: some View {
        if family == .systemMedium {
            HStack(spacing: 12) {
                column(large: true)
                WidgetPanel(label: "TREND") {
                    WidgetLineChart(samples: entry.trend, color: .blue, minSpan: 20) { Double($0.cycleCount) }
                }
            }
        } else {
            column(large: false)
        }
    }

    private func column(large: Bool) -> some View {
        WidgetValueColumn(
            icon: "arrow.triangle.2.circlepath", title: "Cycles", tint: .blue,
            value: entry.status.map { "\($0.cycleCount)" } ?? "--",
            caption: String(localized: "of ~1000 recommended"),
            detail: entry.cyclesDelta30.map { String(localized: "\(String(format: "%+d", $0)) in 30 days") },
            large: large)
    }
}
