import AppIntents
import WidgetKit

struct SelectMetricIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Select Battery Metric"
    static let description: IntentDescription = "Choose which battery metric to display."

    @Parameter(title: "Metric", default: .batteryLevel)
    var metric: WidgetMetric
}
