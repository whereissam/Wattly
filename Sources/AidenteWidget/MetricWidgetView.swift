import SwiftUI
import WidgetKit

/// Router view that dispatches to the appropriate metric sub-view based on selection.
struct MetricWidgetView: View {
    let entry: BatteryEntry
    @Environment(\.widgetFamily) var family

    var body: some View {
        Group {
            switch entry.selectedMetric {
            case .batteryLevel:
                BatteryLevelWidgetView(entry: entry, family: family)
            case .batteryHealth:
                BatteryHealthWidgetView(entry: entry, family: family)
            case .batteryTemperature:
                TemperatureWidgetView(entry: entry, family: family)
            case .batteryCycles:
                BatteryCyclesWidgetView(entry: entry, family: family)
            case .timeRemaining:
                TimeRemainingWidgetView(entry: entry, family: family)
            case .powerAdapter:
                PowerAdapterWidgetView(entry: entry, family: family)
            case .powerConsumption:
                PowerConsumptionWidgetView(entry: entry, family: family)
            case .powerFlow:
                PowerFlowWidgetView(entry: entry, family: family)
            case .maximumCapacity:
                MaxCapacityWidgetView(entry: entry, family: family)
            case .chargeStatus:
                ChargeStatusWidgetView(entry: entry, family: family)
            case .lastCalibration:
                CalibrationWidgetView(entry: entry, family: family)
            case .batterySpecs:
                BatterySpecsWidgetView(entry: entry, family: family)
            }
        }
        .containerBackground(for: .widget) {
            WidgetGradientBackground()
        }
    }
}
