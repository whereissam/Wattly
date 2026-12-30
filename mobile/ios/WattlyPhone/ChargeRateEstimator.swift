import Foundation

/// iOS gives apps only the battery level (in 1 % or, on newer iOS, 5 % steps)
/// and whether it is charging — no voltage, current or watts. This turns level
/// changes into a charging speed.
///
/// Two ways, best first:
/// - **precise**: the time between two level changes that the app saw happen
///   (it looked shortly before each one), so both ends are true step boundaries;
/// - **average**: level gained since the charge was first seen, over the time
///   since. Works after the app was in the background (iOS pauses apps there),
///   but each end can be off by up to one step, so it is rough.
///
/// Codable so the state survives the app being suspended or relaunched.
struct ChargeRateEstimator: Codable, Equatable {
    struct Step: Codable, Equatable {
        let time: Date
        let level: Int
    }

    enum Quality: Equatable { case precise, average }

    struct Rate: Equatable {
        let percentPerMinute: Double
        let quality: Quality
        /// Start of the span the rate covers.
        let since: Date
    }

    /// A change only counts as a boundary if we had looked at most this long before it.
    static let maxBoundaryGap: TimeInterval = 120
    /// Boundaries older than this describe an old speed (the last two are always kept).
    static let window: TimeInterval = 45 * 60
    /// An average over less than this is too noisy to show.
    static let minAverageSpan: TimeInterval = 3 * 60
    /// After this long without a reading the old charge may have been unplugged in between.
    static let staleAfter: TimeInterval = 6 * 3600

    private(set) var start: Step?
    private(set) var last: Step?
    private(set) var boundaries: [Step] = []
    private(set) var levelsSeen: [Int] = []

    /// Records a reading; a reading that is not charging, or a level drop, starts over.
    mutating func record(level: Int, at time: Date, charging: Bool) {
        guard charging else { self = ChargeRateEstimator(); return }
        if let l = last, level < l.level || time.timeIntervalSince(l.time) > Self.staleAfter { self = ChargeRateEstimator() }
        guard let prev = last else {
            start = Step(time: time, level: level)
            last = start
            levelsSeen = [level]
            return
        }
        if level > prev.level {
            // Only a change we watched happen has a known time.
            if time.timeIntervalSince(prev.time) <= Self.maxBoundaryGap {
                boundaries.append(Step(time: time, level: level))
            }
            if !levelsSeen.contains(level) { levelsSeen.append(level) }
        }
        last = Step(time: time, level: level)
        if boundaries.count > 2 {
            let recent = boundaries.filter { time.timeIntervalSince($0.time) <= Self.window }
            boundaries = recent.count >= 2 ? recent : Array(boundaries.suffix(2))
        }
    }

    func rate() -> Rate? {
        if boundaries.count >= 2, let first = boundaries.first, let lastB = boundaries.last, lastB.time > first.time {
            let changes = Double(lastB.level - first.level)
            var minutes = lastB.time.timeIntervalSince(first.time) / 60
            // Seen at the same level well past the usual step time: charging slowed down.
            if let l = last, l.level == lastB.level {
                let avgStep = minutes / Double(boundaries.count - 1)
                let waited = l.time.timeIntervalSince(lastB.time) / 60
                if waited > avgStep * 1.5 { minutes += waited - avgStep }
            }
            return Rate(percentPerMinute: changes / minutes, quality: .precise, since: first.time)
        }
        // Prefer a real boundary as the start of the average: it removes one end's error.
        guard let begin = boundaries.first ?? start, let end = last, end.level > begin.level else { return nil }
        let span = end.time.timeIntervalSince(begin.time)
        guard span >= Self.minAverageSpan else { return nil }
        return Rate(percentPerMinute: Double(end.level - begin.level) / (span / 60), quality: .average, since: begin.time)
    }

    /// Step size iOS reports levels in (e.g. 1 or 5), once two changes were seen.
    var stepSize: Int? {
        let sorted = levelsSeen.sorted()
        let diffs = zip(sorted.dropFirst(), sorted).map { $0 - $1 }.filter { $0 > 0 }
        guard !diffs.isEmpty else { return nil }
        return diffs.reduce(diffs[0]) { gcd($0, $1) }
    }

    /// Battery-side watts for a battery of `capacityWh`.
    func watts(capacityWh: Double) -> Double? {
        rate().map { $0.percentPerMinute / 100 * capacityWh * 60 }
    }

    /// Minutes from `level` to `target` at the current rate (ignores the slow-down above 80 %).
    func minutes(from level: Int, to target: Int) -> Double? {
        guard target > level, let r = rate(), r.percentPerMinute > 0 else { return nil }
        return Double(target - level) / r.percentPerMinute
    }

    private func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
}
