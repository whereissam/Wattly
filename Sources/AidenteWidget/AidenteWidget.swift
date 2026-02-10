import SwiftUI
import WidgetKit

@main
struct AidenteWidgets: WidgetBundle {
    var body: some Widget {
        BatteryStatusWidget()
        HealthTrendWidget()
        FullDashboardWidget()
    }
}

// MARK: - Battery Status (Small)

struct BatteryStatusWidget: Widget {
    let kind = "BatteryStatus"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BatteryTimelineProvider()) { entry in
            SmallBatteryView(entry: entry)
        }
        .configurationDisplayName("Battery Status")
        .description("Battery percentage, health, and temperature at a glance.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - Health Trend (Medium)

struct HealthTrendWidget: Widget {
    let kind = "HealthTrend"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BatteryTimelineProvider()) { entry in
            MediumHealthView(entry: entry)
        }
        .configurationDisplayName("Health Trend")
        .description("30-day battery health sparkline with key metrics.")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: - Full Dashboard (Large)

struct FullDashboardWidget: Widget {
    let kind = "FullDashboard"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BatteryTimelineProvider()) { entry in
            LargeDashboardView(entry: entry)
        }
        .configurationDisplayName("Battery Dashboard")
        .description("Full battery dashboard with health, cycles, and capacity sparklines.")
        .supportedFamilies([.systemLarge])
    }
}
