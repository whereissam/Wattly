import Foundation

/// iOS gives apps only the battery level (in 1 % steps) and whether it is
/// charging — no voltage, current or watts. This turns the timing of level
/// steps into an estimate of the power going into the battery.
struct ChargeRateEstimator: Equatable {
    struct Step: Equatable { let time: Date; let level: Int }

    /// Only the recent past describes the current speed.
    static let window: TimeInterval = 15 * 60

    private(set) var steps: [Step] = []

    /// Records the level; resets whenever charging stops or the level drops.
    mutating func record(level: Int, at time: Date, charging: Bool) {
        guard charging else { steps.removeAll(); return }
        if let last = steps.last {
            if level < last.level { steps = [Step(time: time, level: level)]; return }
            if level == last.level { return }
        }
        steps.append(Step(time: time, level: level))
        steps.removeAll { time.timeIntervalSince($0.time) > Self.window }
        if steps.isEmpty { steps = [Step(time: time, level: level)] }
    }

    /// Percent per minute, or nil until two level changes have been seen.
    /// The first step is when we started watching, not a real change, so a
    /// rate needs at least two observed changes after it (three steps).
    func percentPerMinute(now: Date) -> Double? {
        guard steps.count >= 3, let first = steps.dropFirst().first, let last = steps.last, last.time > first.time else { return nil }
        let changes = Double(last.level - first.level)
        var minutes = last.time.timeIntervalSince(first.time) / 60
        // If the next step is overdue, charging slowed down: count the wait too.
        let avgStep = minutes / changes
        let sinceLast = now.timeIntervalSince(last.time) / 60
        if sinceLast > avgStep * 1.5 { minutes += sinceLast - avgStep }
        return minutes > 0 ? changes / minutes : nil
    }

    /// Battery-side watts for a battery of `capacityWh`.
    func watts(capacityWh: Double, now: Date) -> Double? {
        percentPerMinute(now: now).map { $0 / 100 * capacityWh * 60 }
    }

    /// Minutes from `level` to `target` at the current rate (ignores the slow-down above 80 %).
    func minutes(from level: Int, to target: Int, now: Date) -> Double? {
        guard target > level, let rate = percentPerMinute(now: now), rate > 0 else { return nil }
        return Double(target - level) / rate
    }
}
