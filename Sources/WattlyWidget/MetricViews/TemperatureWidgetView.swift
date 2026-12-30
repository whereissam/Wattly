import SwiftUI
import WidgetKit
import BatteryKit
import WattlyKit

struct TemperatureWidgetView: View {
    let entry: BatteryEntry
    let family: WidgetFamily

    var body: some View {
        if family == .systemMedium {
            HStack(spacing: 12) {
                column(large: true)
                WidgetPanel(label: "24 HOURS") {
                    WidgetLineChart(live: entry.live, color: tempColor, minSpan: 2) { $0.temperature > 0 ? $0.temperature : nil }
                }
            }
        } else {
            column(large: false)
        }
    }

    private func column(large: Bool) -> some View {
        WidgetValueColumn(
            icon: "thermometer.medium", title: "Temperature", tint: tempColor,
            value: temp.map { String(format: "%.1f", $0) } ?? "--", unit: "°C",
            caption: temp.map(WidgetColors.temperatureLabel), captionColor: tempColor,
            detail: range, large: large)
    }

    private var temp: Double? {
        guard let t = entry.status?.temperature, t > 0 else { return nil }
        return t
    }

    /// "24 小時 28.1–33.4°C"
    private var range: String? {
        let temps = entry.live.map(\.temperature).filter { $0 > 0 }
        guard let lo = temps.min(), let hi = temps.max(), temps.count >= 2 else { return nil }
        return String(localized: "24h \(String(format: "%.0f–%.0f°C", lo, hi))")
    }

    private var tempColor: Color {
        temp.map(WidgetColors.temperature) ?? .secondary
    }
}
