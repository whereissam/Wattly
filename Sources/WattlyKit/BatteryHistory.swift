import Foundation
import BatteryKit

/// A single daily battery sample.
public struct BatterySample: Codable, Sendable {
    public let date: Date
    public let maxCapacity: Int
    public let designCapacity: Int
    public let cycleCount: Int
    public let healthPercent: Double

    public init(date: Date, maxCapacity: Int, designCapacity: Int, cycleCount: Int, healthPercent: Double) {
        self.date = date
        self.maxCapacity = maxCapacity
        self.designCapacity = designCapacity
        self.cycleCount = cycleCount
        self.healthPercent = healthPercent
    }
}

/// Collects and persists daily battery samples for trend analysis.
public final class BatteryHistory: @unchecked Sendable {

    public static let shared = BatteryHistory()

    private var samples: [BatterySample] = []
    private let lock = NSLock()
    private let calendar = Calendar.current

    private static let fileURL: URL =
        SharedContainer.sharedDirectory.appendingPathComponent("battery-history.json")

    private init() {
        load()
    }

    /// Record a sample from current battery status. Deduplicates to one per calendar day.
    public func recordSample(from status: BatteryStatus) {
        lock.lock()
        defer { lock.unlock() }

        let today = calendar.startOfDay(for: Date())

        // Skip if we already have a sample today
        if let last = samples.last,
           calendar.isDate(last.date, inSameDayAs: today) {
            return
        }

        let sample = BatterySample(
            date: today,
            maxCapacity: status.maxCapacity,
            designCapacity: status.designCapacity,
            cycleCount: status.cycleCount,
            healthPercent: status.healthPercent
        )
        samples.append(sample)

        // Keep last 365 days
        if samples.count > 365 {
            samples = Array(samples.suffix(365))
        }

        save()
    }

    /// All recorded samples (oldest first).
    public var allSamples: [BatterySample] {
        lock.lock()
        defer { lock.unlock() }
        return samples
    }

    /// Health change over the last N days. Negative means health decreased.
    public func healthDelta(days: Int) -> Double? {
        lock.lock()
        defer { lock.unlock() }

        guard samples.count >= 2 else { return nil }
        let cutoff = calendar.date(byAdding: .day, value: -days, to: Date())!
        guard let oldest = samples.first(where: { $0.date >= cutoff }) else { return nil }
        guard let newest = samples.last else { return nil }
        guard !calendar.isDate(oldest.date, inSameDayAs: newest.date) else { return nil }
        return newest.healthPercent - oldest.healthPercent
    }

    /// Cycle count change over the last N days.
    public func cyclesDelta(days: Int) -> Int? {
        lock.lock()
        defer { lock.unlock() }

        guard samples.count >= 2 else { return nil }
        let cutoff = calendar.date(byAdding: .day, value: -days, to: Date())!
        guard let oldest = samples.first(where: { $0.date >= cutoff }) else { return nil }
        guard let newest = samples.last else { return nil }
        guard !calendar.isDate(oldest.date, inSameDayAs: newest.date) else { return nil }
        return newest.cycleCount - oldest.cycleCount
    }

    /// Average daily health loss over all recorded history.
    public func averageDailyHealthLoss() -> Double? {
        lock.lock()
        defer { lock.unlock() }

        guard let first = samples.first, let last = samples.last else { return nil }
        let days = calendar.dateComponents([.day], from: first.date, to: last.date).day ?? 0
        guard days > 0 else { return nil }
        let totalLoss = first.healthPercent - last.healthPercent
        return totalLoss / Double(days)
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: Self.fileURL),
              let decoded = try? JSONDecoder().decode([BatterySample].self, from: data) else { return }
        samples = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(samples) {
            SharedContainer.write(data, to: Self.fileURL)
        }
    }
}
