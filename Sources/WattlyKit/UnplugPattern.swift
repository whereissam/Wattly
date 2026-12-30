import Foundation

/// Learns when the Mac usually comes off the charger in the morning, so a
/// top-up to 100% can finish just before then instead of the battery sitting
/// at 100% all night.
///
/// Only unplugs that end a long plug-in (an hour or more) count: moving the
/// laptop between rooms says nothing about the morning routine. Weekdays and
/// weekends are learned apart.
public struct UnplugPattern: Codable, Sendable, Equatable {
    /// Qualifying unplug times, newest last.
    public private(set) var unplugs: [Date]

    /// Plugged in at least this long for an unplug to count.
    public static let minimumPlugDuration: TimeInterval = 60 * 60
    /// Mornings: unplugs between 04:00 and 13:00 local time.
    static let morningStartMinute = 4 * 60
    static let morningEndMinute = 13 * 60
    /// Look back this many days when predicting.
    static let lookbackDays = 28
    /// Keep this many days of history.
    static let retentionDays = 60
    /// Mornings needed (per weekday/weekend group) before predicting.
    public static let requiredMornings = 3
    /// Mornings within this many minutes of the median agree with it.
    static let clusterMinutes = 45

    public init(unplugs: [Date] = []) {
        self.unplugs = unplugs
    }

    /// Record an unplug. Returns false when it doesn't count (short plug-in).
    @discardableResult
    public mutating func record(unpluggedAt date: Date, pluggedFor duration: TimeInterval,
                                calendar: Calendar = .current) -> Bool {
        guard duration >= Self.minimumPlugDuration else { return false }
        unplugs.append(date)
        let cutoff = calendar.date(byAdding: .day, value: -Self.retentionDays, to: date) ?? date
        unplugs.removeAll { $0 < cutoff }
        return true
    }

    /// The first morning unplug of each day before `day`, in the same group
    /// (weekday or weekend) as `day`, as minutes after midnight.
    func mornings(before day: Date, calendar: Calendar) -> [Int] {
        let dayStart = calendar.startOfDay(for: day)
        guard let from = calendar.date(byAdding: .day, value: -Self.lookbackDays, to: dayStart) else { return [] }
        let weekend = calendar.isDateInWeekend(day)
        var firstByDay: [Date: Int] = [:]
        for date in unplugs where date >= from && date < dayStart {
            guard calendar.isDateInWeekend(date) == weekend else { continue }
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            guard minute >= Self.morningStartMinute, minute < Self.morningEndMinute else { continue }
            let key = calendar.startOfDay(for: date)
            firstByDay[key] = min(firstByDay[key] ?? .max, minute)
        }
        return firstByDay.values.sorted()
    }

    /// When the Mac will probably be unplugged on `day`, or nil while the
    /// pattern isn't clear yet. Leans early (the earlier quarter of the usual
    /// times) so the battery is full in time on most days.
    public func predictedUnplug(on day: Date, calendar: Calendar = .current) -> Date? {
        let minutes = mornings(before: day, calendar: calendar)
        guard minutes.count >= Self.requiredMornings else { return nil }
        let median = minutes[minutes.count / 2]
        let cluster = minutes.filter { abs($0 - median) <= Self.clusterMinutes }
        // Most mornings must agree; a scattered routine isn't a pattern.
        guard cluster.count >= Self.requiredMornings,
              Double(cluster.count) >= Double(minutes.count) * 0.6 else { return nil }
        let early = cluster[(cluster.count - 1) / 4]
        return calendar.date(byAdding: .minute, value: early, to: calendar.startOfDay(for: day))
    }

    /// How many of the mornings needed for `day`'s group are recorded so far
    /// (capped at `requiredMornings`), for "Learning: 2 of 3 mornings".
    public func morningsRecorded(for day: Date, calendar: Calendar = .current) -> Int {
        min(mornings(before: day, calendar: calendar).count, Self.requiredMornings)
    }

    // MARK: - Planning

    /// How long before the unplug time to start charging, from the current
    /// level: about 2 minutes per percent, at least 45 min and at most 2.5 h.
    public static func leadTime(fromPercent percent: Int) -> TimeInterval {
        let minutes = min(max((100 - percent) * 2, 45), 150)
        return TimeInterval(minutes * 60)
    }

    /// Whether a learned top-up should start now for an unplug expected at `unplug`.
    public static func shouldStartTopUp(now: Date, unplug: Date, percent: Int) -> Bool {
        guard percent < 100 else { return false }
        let start = unplug.addingTimeInterval(-leadTime(fromPercent: percent))
        // Stop offering it 15 min after the usual time: it's late for today.
        return now >= start && now < unplug.addingTimeInterval(15 * 60)
    }

    // MARK: - Persistence

    private static let fileURL: URL =
        SharedContainer.sharedDirectory.appendingPathComponent("unplug-pattern.json")

    public static func load() -> UnplugPattern {
        guard let data = try? Data(contentsOf: fileURL),
              let pattern = try? JSONDecoder().decode(UnplugPattern.self, from: data) else {
            return UnplugPattern()
        }
        return pattern
    }

    public func save() {
        if let data = try? JSONEncoder().encode(self) {
            SharedContainer.write(data, to: Self.fileURL)
        }
    }
}
