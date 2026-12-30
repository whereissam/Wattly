import WidgetKit
import BatteryKit
import WattlyKit

struct ConfigurableTimelineProvider: AppIntentTimelineProvider {

    private static let cachedHardwareInfo = HardwareDetector().detect()

    func placeholder(in context: Context) -> BatteryEntry {
        BatteryEntry(
            date: .now,
            status: nil,
            samples: [],
            healthDelta30: nil,
            cyclesDelta30: nil,
            hardwareInfo: nil,
            sharedState: nil,
            selectedMetric: .batteryLevel
        )
    }

    func snapshot(for configuration: SelectMetricIntent, in context: Context) async -> BatteryEntry {
        makeEntry(metric: configuration.metric)
    }

    func timeline(for configuration: SelectMetricIntent, in context: Context) async -> Timeline<BatteryEntry> {
        let entry = makeEntry(metric: configuration.metric)
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 15, to: entry.date)!
        return Timeline(entries: [entry], policy: .after(nextUpdate))
    }

    private func makeEntry(metric: WidgetMetric) -> BatteryEntry {
        let reader = BatteryReader()
        let status = try? reader.readStatus()
        let history = BatteryHistory.shared
        let samples = Array(history.allSamples.suffix(30))
        let hw = Self.cachedHardwareInfo
        let shared = WidgetSharedState.load()
        return BatteryEntry(
            date: .now,
            status: status,
            samples: samples,
            healthDelta30: history.healthDelta(days: 30),
            cyclesDelta30: history.cyclesDelta(days: 30),
            hardwareInfo: hw,
            sharedState: shared,
            selectedMetric: metric,
            live: LiveHistory.shared.samples()
        )
    }
}
