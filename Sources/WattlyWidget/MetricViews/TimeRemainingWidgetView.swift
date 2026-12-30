import SwiftUI
import WidgetKit
import BatteryKit
import WattlyKit

struct TimeRemainingWidgetView: View {
    let entry: BatteryEntry
    let family: WidgetFamily

    var body: some View {
        if family == .systemMedium {
            HStack(spacing: 12) {
                column(large: true)
                WidgetPanel(label: "24 HOURS") {
                    WidgetLineChart(live: entry.live, color: .indigo, minSpan: 10) { Double($0.percent) }
                }
            }
        } else {
            column(large: false)
        }
    }

    private func column(large: Bool) -> some View {
        WidgetValueColumn(
            icon: "clock.fill", title: "Time Remaining", tint: .indigo,
            value: value, caption: caption,
            detail: entry.status.map { String(localized: "Battery \($0.currentPercent)%") },
            large: large)
    }

    private var value: String {
        if let ttf = entry.status?.timeToFull, ttf > 0 { return WidgetFormat.minutes(ttf) }
        if let tte = entry.status?.timeToEmpty, tte > 0 { return WidgetFormat.minutes(tte) }
        return "--"
    }

    private var caption: String {
        if (entry.status?.timeToFull ?? 0) > 0 { return String(localized: "until full") }
        if (entry.status?.timeToEmpty ?? 0) > 0 { return String(localized: "until empty") }
        return entry.status?.isACConnected == true ? String(localized: "Fully charged") : String(localized: "Calculating...")
    }
}
