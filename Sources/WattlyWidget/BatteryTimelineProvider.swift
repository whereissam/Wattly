import WidgetKit
import BatteryKit
import WattlyKit

struct BatteryEntry: TimelineEntry {
    let date: Date
    let status: BatteryStatus?
    let samples: [BatterySample]
    let healthDelta30: Double?
    let cyclesDelta30: Int?
    var hardwareInfo: HardwareInfo? = nil
    var sharedState: WidgetSharedState? = nil
    var selectedMetric: WidgetMetric = .batteryLevel
    /// The last 24 hours of percent, temperature and system watts.
    var live: [LiveSample] = []
}

struct BatteryTimelineProvider: TimelineProvider {

    private static let cachedHardwareInfo = HardwareDetector().detect()

    func placeholder(in context: Context) -> BatteryEntry {
        BatteryEntry(
            date: .now,
            status: nil,
            samples: [],
            healthDelta30: nil,
            cyclesDelta30: nil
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
            live: LiveHistory.shared.samples()
        )
    }
}
