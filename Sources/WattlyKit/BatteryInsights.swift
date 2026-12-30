import Foundation

/// Insights derived from data Wattly already records: charge sessions,
/// the 24-hour live history and hourly power use. Pure functions, so they
/// can be tested without hardware.
public enum BatteryInsights {

    // MARK: - Charging habits

    public struct ChargeHabits: Equatable, Sendable {
        public let sessionCount: Int
        public let perWeek: Double
        /// Median percent a charge started and ended at.
        public let typicalStart: Int
        public let typicalEnd: Int
        public let averageWatts: Double
        /// Share of sessions that ended at 100% (0...1).
        public let fullChargeShare: Double
    }

    /// Charging habits over the last `days` days; nil with no sessions there.
    public static func chargeHabits(_ sessions: [ChargeSession], now: Date = Date(), days: Int = 30) -> ChargeHabits? {
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        let recent = sessions.filter { $0.end >= cutoff && $0.end <= now }
        guard !recent.isEmpty else { return nil }
        // Spread over the span actually covered, at least a week, so two
        // sessions on the first day don't read as "14 a week".
        let firstStart = recent.map(\.start).min()!
        let spanDays = max(7, now.timeIntervalSince(firstStart) / 86_400)
        let watts = recent.map(\.avgWatts).filter { $0 > 0 }
        return ChargeHabits(
            sessionCount: recent.count,
            perWeek: Double(recent.count) / spanDays * 7,
            typicalStart: median(recent.map(\.startPercent)),
            typicalEnd: median(recent.map(\.endPercent)),
            averageWatts: watts.isEmpty ? 0 : watts.reduce(0, +) / Double(watts.count),
            fullChargeShare: Double(recent.filter { $0.endPercent >= 100 }.count) / Double(recent.count)
        )
    }

    // MARK: - Time at high charge and heat (live history)

    public struct ChargeExposure: Equatable, Sendable {
        /// Share of the covered time at or above 80% / 95% (0...1).
        public let atOrAbove80: Double
        public let atOrAbove95: Double
        public let averagePercent: Double
        public let coveredHours: Double
    }

    public struct HeatExposure: Equatable, Sendable {
        public let average: Double
        public let maximum: Double
        public let minutesAtOrAbove35: Double
        public let coveredHours: Double
    }

    /// Longest gap one sample stands for. The app records about once a
    /// minute; a longer gap (asleep, app closed) is not counted as time.
    static let maxSampleSpan: TimeInterval = 10 * 60

    /// Each sample weighted by the time until the next one (capped).
    private static func weighted(_ samples: [LiveSample]) -> [(LiveSample, TimeInterval)] {
        let sorted = samples.sorted { $0.date < $1.date }
        guard sorted.count >= 2 else { return [] }
        return zip(sorted, sorted.dropFirst()).map { a, b in
            (a, min(b.date.timeIntervalSince(a.date), maxSampleSpan))
        }
    }

    public static func chargeExposure(_ samples: [LiveSample]) -> ChargeExposure? {
        let w = weighted(samples)
        let total = w.reduce(0) { $0 + $1.1 }
        guard total >= 30 * 60 else { return nil }
        func share(_ p: (LiveSample) -> Bool) -> Double {
            w.filter { p($0.0) }.reduce(0) { $0 + $1.1 } / total
        }
        return ChargeExposure(
            atOrAbove80: share { $0.percent >= 80 },
            atOrAbove95: share { $0.percent >= 95 },
            averagePercent: w.reduce(0) { $0 + Double($1.0.percent) * $1.1 } / total,
            coveredHours: total / 3600
        )
    }

    public static func heatExposure(_ samples: [LiveSample]) -> HeatExposure? {
        let w = weighted(samples.filter { $0.temperature > 0 })
        let total = w.reduce(0) { $0 + $1.1 }
        guard total >= 30 * 60 else { return nil }
        return HeatExposure(
            average: w.reduce(0) { $0 + $1.0.temperature * $1.1 } / total,
            maximum: samples.map(\.temperature).max() ?? 0,
            minutesAtOrAbove35: w.filter { $0.0.temperature >= 35 }.reduce(0) { $0 + $1.1 } / 60,
            coveredHours: total / 3600
        )
    }

    // MARK: - Power use by hour of day

    /// Average system watts for each hour of the day (0...23) that has data.
    public static func hourlyProfile(_ hours: [PowerHourSample], calendar: Calendar = .current) -> [Int: Double] {
        var sum = [Int: Double](), count = [Int: Int]()
        for h in hours where h.count > 0 {
            let hour = calendar.component(.hour, from: h.hourStart)
            sum[hour, default: 0] += h.sumWatts
            count[hour, default: 0] += h.count
        }
        return sum.reduce(into: [:]) { out, kv in out[kv.key] = kv.value / Double(count[kv.key]!) }
    }

    // MARK: - Lifespan

    /// When health is likely to reach `threshold`, at the observed daily loss.
    /// Nil when there is no loss to go on, health is already there, or it is
    /// more than 20 years away (too far to mean anything).
    public static func projectedDate(health: Double, dailyLoss: Double, threshold: Double = 80,
                                     now: Date = Date()) -> Date? {
        guard dailyLoss > 0, health > threshold else { return nil }
        let days = (health - threshold) / dailyLoss
        guard days <= 365 * 20 else { return nil }
        return now.addingTimeInterval(days * 86_400)
    }

    // MARK: -

    private static func median(_ values: [Int]) -> Int {
        let s = values.sorted()
        let mid = s.count / 2
        return s.count % 2 == 1 ? s[mid] : Int((Double(s[mid - 1] + s[mid]) / 2).rounded())
    }
}
