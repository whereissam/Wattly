import WidgetKit
import BatteryKit
import WattlyKit

/// Static timeline provider that always uses a fixed metric (no user configuration needed).
struct MetricTimelineProvider: TimelineProvider {

    let metric: WidgetMetric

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
            selectedMetric: metric
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (BatteryEntry) -> Void) {
        completion(makeEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BatteryEntry>) -> Void) {
        let entry = makeEntry()
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 15, to: entry.date)!
        completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
    }

    private func makeEntry() -> BatteryEntry {
        let reader = BatteryReader()
        let status = try? reader.readStatus()
        let history = BatteryHistory.shared
        let samples = Array(history.allSamples.suffix(30))
        return BatteryEntry(
            date: .now,
            status: status,
            samples: samples,
            healthDelta30: history.healthDelta(days: 30),
            cyclesDelta30: history.cyclesDelta(days: 30),
            hardwareInfo: Self.cachedHardwareInfo,
            sharedState: WidgetSharedState.load(),
            selectedMetric: metric,
            live: LiveHistory.shared.samples()
        )
    }
}
