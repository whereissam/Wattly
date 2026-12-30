import SwiftUI
import WidgetKit
import AppIntents

@main
struct WattlyWidgets: WidgetBundle {
    var body: some Widget {
        // Fixed layout widgets
        BatteryStatusWidget()
        ChargeControlsWidget()
        HealthTrendWidget()
        FullDashboardWidget()

        // Configurable (user picks any metric)
        ConfigurableMetricWidget()

        // Dedicated widgets for each dashboard card
        BatteryLevelWidget()
        BatteryHealthWidget()
        TemperatureWidget()
        CyclesWidget()
        TimeRemainingWidget()
        PowerAdapterWidget()
        PowerConsumptionWidget()
        PowerFlowWidget()
        MaxCapacityWidget()
        ChargeStatusWidget()
        CalibrationWidget()
        BatterySpecsWidget()
    }
}

// MARK: - Configurable Metric Widget (Small + Medium)

struct ConfigurableMetricWidget: Widget {
    let kind = "ConfigurableMetric"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: SelectMetricIntent.self,
            provider: ConfigurableTimelineProvider()
        ) { entry in
            MetricWidgetView(entry: entry)
        }
        .configurationDisplayName("Battery Metric")
        .description("Pick any battery metric to display.")
        .supportedFamilies([.systemSmall, .systemMedium])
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

// MARK: - Dedicated Metric Widgets

struct BatteryLevelWidget: Widget {
    let kind = "BatteryLevel"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MetricTimelineProvider(metric: .batteryLevel)) { entry in
            MetricWidgetView(entry: entry)
        }
        .configurationDisplayName("Battery Level")
        .description("Current charge percentage and power source.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct BatteryHealthWidget: Widget {
    let kind = "BatteryHealthDedicated"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MetricTimelineProvider(metric: .batteryHealth)) { entry in
            MetricWidgetView(entry: entry)
        }
        .configurationDisplayName("Battery Health")
        .description("Health percentage with 30-day trend.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct TemperatureWidget: Widget {
    let kind = "Temperature"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MetricTimelineProvider(metric: .batteryTemperature)) { entry in
            MetricWidgetView(entry: entry)
        }
        .configurationDisplayName("Battery Temperature")
        .description("Current battery temperature.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct CyclesWidget: Widget {
    let kind = "Cycles"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MetricTimelineProvider(metric: .batteryCycles)) { entry in
            MetricWidgetView(entry: entry)
        }
        .configurationDisplayName("Battery Cycles")
        .description("Cycle count with 30-day trend.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct TimeRemainingWidget: Widget {
    let kind = "TimeRemaining"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MetricTimelineProvider(metric: .timeRemaining)) { entry in
            MetricWidgetView(entry: entry)
        }
        .configurationDisplayName("Time Remaining")
        .description("Time to full or empty.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct PowerAdapterWidget: Widget {
    let kind = "PowerAdapter"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MetricTimelineProvider(metric: .powerAdapter)) { entry in
            MetricWidgetView(entry: entry)
        }
        .configurationDisplayName("Power Adapter")
        .description("Adapter name, watts, and voltage.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct PowerConsumptionWidget: Widget {
    let kind = "PowerConsumption"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MetricTimelineProvider(metric: .powerConsumption)) { entry in
            MetricWidgetView(entry: entry)
        }
        .configurationDisplayName("Power Consumption")
        .description("System power draw in watts.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct PowerFlowWidget: Widget {
    let kind = "PowerFlowDedicated"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MetricTimelineProvider(metric: .powerFlow)) { entry in
            MetricWidgetView(entry: entry)
        }
        .configurationDisplayName("Power Flow")
        .description("Energy flow diagram.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct MaxCapacityWidget: Widget {
    let kind = "MaxCapacity"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MetricTimelineProvider(metric: .maximumCapacity)) { entry in
            MetricWidgetView(entry: entry)
        }
        .configurationDisplayName("Maximum Capacity")
        .description("Battery capacity and wear level.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct ChargeStatusWidget: Widget {
    let kind = "ChargeStatus"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MetricTimelineProvider(metric: .chargeStatus)) { entry in
            MetricWidgetView(entry: entry)
        }
        .configurationDisplayName("Charge Status")
        .description("Charge control state and sailing mode.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct CalibrationWidget: Widget {
    let kind = "Calibration"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MetricTimelineProvider(metric: .lastCalibration)) { entry in
            MetricWidgetView(entry: entry)
        }
        .configurationDisplayName("Last Calibration")
        .description("Calibration date and reminder.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct BatterySpecsWidget: Widget {
    let kind = "BatterySpecs"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MetricTimelineProvider(metric: .batterySpecs)) { entry in
            MetricWidgetView(entry: entry)
        }
        .configurationDisplayName("Battery Specs")
        .description("Model, chip, and battery age.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
