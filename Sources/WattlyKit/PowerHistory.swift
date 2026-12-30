import Foundation

/// One hour's worth of aggregated system power draw.
///
/// Samples are accumulated into the current hour bucket; `averageWatts`
/// gives the mean draw over all samples recorded in that hour.
public struct PowerHourSample: Codable, Sendable {
    public let hourStart: Date
    public var sumWatts: Double
    public var count: Int

    public init(hourStart: Date, sumWatts: Double, count: Int) {
        self.hourStart = hourStart
        self.sumWatts = sumWatts
        self.count = count
    }

    public var averageWatts: Double {
        count > 0 ? sumWatts / Double(count) : 0
    }
}

/// Collects and persists hourly-averaged system power draw for the last
/// ~48 hours, so the popover can show a sparkline of recent consumption.
///
/// Entirely local — no network, no helper. Mirrors the persistence pattern
/// of `BatteryHistory` and `StressScoreEngine`.
public final class PowerHistory: @unchecked Sendable {

    public static let shared = PowerHistory()

    /// Hours retained on disk. The UI typically shows the last 24.
    private static let retainedHours = 48

    private var samples: [PowerHourSample] = []
    private let lock = NSLock()
    private let calendar = Calendar.current

    private static let fileURL: URL =
        SharedContainer.sharedDirectory.appendingPathComponent("power-history.json")

    private init() {
        load()
    }

    /// Record an instantaneous system power reading in watts. Readings are
    /// folded into the current hour's running average.
    public func recordSample(systemWatts: Double) {
        guard systemWatts >= 0, systemWatts.isFinite else { return }

        lock.lock()
        defer { lock.unlock() }

        guard let hourStart = startOfHour(for: Date()) else { return }

        if let last = samples.last, last.hourStart == hourStart {
            samples[samples.count - 1].sumWatts += systemWatts
            samples[samples.count - 1].count += 1
        } else {
            samples.append(PowerHourSample(hourStart: hourStart, sumWatts: systemWatts, count: 1))
            if samples.count > Self.retainedHours {
                samples = Array(samples.suffix(Self.retainedHours))
            }
        }

        save()
    }

    /// All retained hourly samples (oldest first), for export.
    public var allSamples: [PowerHourSample] {
        lock.lock()
        defer { lock.unlock() }
        return samples
    }

    /// Hourly samples for the last `hours` hours (oldest first).
    public func recentHours(_ hours: Int = 24) -> [PowerHourSample] {
        lock.lock()
        defer { lock.unlock() }

        guard let cutoff = calendar.date(byAdding: .hour, value: -hours, to: Date()) else {
            return samples
        }
        return samples.filter { $0.hourStart >= cutoff }
    }

    /// Average system draw over the last `hours` hours, weighted by sample count.
    public func averageWatts(overLast hours: Int = 24) -> Double? {
        let recent = recentHours(hours)
        let totalCount = recent.reduce(0) { $0 + $1.count }
        guard totalCount > 0 else { return nil }
        let totalSum = recent.reduce(0.0) { $0 + $1.sumWatts }
        return totalSum / Double(totalCount)
    }

    // MARK: - Helpers

    private func startOfHour(for date: Date) -> Date? {
        let comps = calendar.dateComponents([.year, .month, .day, .hour], from: date)
        return calendar.date(from: comps)
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: Self.fileURL),
              let decoded = try? JSONDecoder().decode([PowerHourSample].self, from: data) else { return }
        samples = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(samples) {
            SharedContainer.write(data, to: Self.fileURL)
        }
    }
}
