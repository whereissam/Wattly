import Foundation
import BatteryKit

/// Timer-based schedule controller that evaluates charge schedules every 60 seconds
/// and adjusts the charge limit accordingly.
public final class ScheduleController: @unchecked Sendable {

    /// Called when the schedule wants to change the charge limit.
    public var onLimitChange: (@Sendable (Int) -> Void)?

    /// Called when the active schedule changes (or becomes nil).
    public var onActiveScheduleChange: (@Sendable (ScheduleEntry?) -> Void)?

    /// Called when no schedule is active (revert to user's base limit).
    public var onScheduleDeactivated: (@Sendable () -> Void)?

    /// Provider for current battery state. Called from background thread.
    public var batteryStatusProvider: (@Sendable () -> (percent: Int, minutesToFull: Int?))?

    private var entries: [ScheduleEntry] = []
    private var _activeEntryId: UUID?
    private var timer: DispatchSourceTimer?
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "\(BundleIDs.app).schedule")

    public init() {}

    deinit {
        stop()
    }

    public func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 60.0)
        timer.setEventHandler { [weak self] in
            self?.evaluate()
        }
        timer.resume()
        self.timer = timer
    }

    public func stop() {
        timer?.cancel()
        timer = nil
    }

    public func setEntries(_ entries: [ScheduleEntry]) {
        lock.lock()
        self.entries = entries
        lock.unlock()
        queue.async { [weak self] in
            self?.evaluate()
        }
    }

    // MARK: - Evaluation

    private func evaluate() {
        let now = Date()
        let calendar = Calendar.current
        guard let weekday = Weekday(rawValue: calendar.component(.weekday, from: now)) else { return }
        let currentMinutes = calendar.component(.hour, from: now) * 60
            + calendar.component(.minute, from: now)

        lock.lock()
        let entries = self.entries.filter(\.enabled)
        let prevActiveId = _activeEntryId
        lock.unlock()

        var bestLimit: Int?
        var activeEntry: ScheduleEntry?

        for entry in entries {
            guard entry.days.contains(weekday) else { continue }

            if let limit = resolveLimit(entry: entry, currentMinutes: currentMinutes) {
                // Most restrictive (lowest) limit wins
                if bestLimit == nil || limit < bestLimit! {
                    bestLimit = limit
                    activeEntry = entry
                }
            }
        }

        lock.lock()
        _activeEntryId = activeEntry?.id
        lock.unlock()

        if let limit = bestLimit {
            onLimitChange?(limit)
        } else if prevActiveId != nil {
            onScheduleDeactivated?()
        }

        if prevActiveId != activeEntry?.id {
            onActiveScheduleChange?(activeEntry)
        }

        // Clean up expired one-time entries
        cleanUpOneTimeEntries()
    }

    /// The next time, within 24 h, that a schedule raises the limit (a charge
    /// window opening, or a ready-by charge starting), so charging can be
    /// allowed then even if the Mac is asleep.
    public func nextChargeStart(after now: Date = Date(), calendar: Calendar = .current) -> Date? {
        lock.lock()
        let entries = self.entries.filter(\.enabled)
        lock.unlock()
        let currentPercent = batteryStatusProvider?().percent ?? 100
        let today = calendar.startOfDay(for: now)
        var best: Date?
        for offset in 0...1 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let weekday = Weekday(rawValue: calendar.component(.weekday, from: day)) else { continue }
            for entry in entries where entry.days.contains(weekday) && entry.targetPercent > entry.outsidePercent {
                let startMinute: Int
                switch entry.mode {
                case .window:
                    startMinute = minutesFrom(entry.startTime)
                case .readyBy:
                    let needed = max(0, entry.targetPercent - currentPercent)
                    guard needed > 0 else { continue }
                    startMinute = minutesFrom(entry.endTime)
                        - estimateChargeMinutes(percentNeeded: needed, currentPercent: currentPercent, minutesToFull: nil)
                }
                guard let start = calendar.date(byAdding: .minute, value: startMinute, to: day),
                      start > now, start.timeIntervalSince(now) <= 24 * 3600 else { continue }
                if best.map({ start < $0 }) ?? true { best = start }
            }
        }
        return best
    }

    private func resolveLimit(entry: ScheduleEntry, currentMinutes: Int) -> Int? {
        switch entry.mode {
        case .window:
            let start = minutesFrom(entry.startTime)
            let end = minutesFrom(entry.endTime)
            let inWindow = isInRange(current: currentMinutes, start: start, end: end)
            return inWindow ? entry.targetPercent : entry.outsidePercent

        case .readyBy:
            let readyAt = minutesFrom(entry.endTime)
            let info = batteryStatusProvider?()
            let currentPercent = info?.percent ?? 100
            let percentNeeded = max(0, entry.targetPercent - currentPercent)

            guard percentNeeded > 0 else {
                return entry.outsidePercent
            }

            let chargeMinutes = estimateChargeMinutes(
                percentNeeded: percentNeeded,
                currentPercent: currentPercent,
                minutesToFull: info?.minutesToFull
            )
            let startAt = (readyAt - chargeMinutes + 1440) % 1440
            let inWindow = isInRange(current: currentMinutes, start: startAt, end: readyAt)
            return inWindow ? entry.targetPercent : entry.outsidePercent
        }
    }

    private func isInRange(current: Int, start: Int, end: Int) -> Bool {
        if start <= end {
            return current >= start && current < end
        } else {
            // Overnight range (e.g., 22:00–06:00)
            return current >= start || current < end
        }
    }

    private func minutesFrom(_ dc: DateComponents) -> Int {
        (dc.hour ?? 0) * 60 + (dc.minute ?? 0)
    }

    private func estimateChargeMinutes(percentNeeded: Int, currentPercent: Int, minutesToFull: Int?) -> Int {
        if let ttf = minutesToFull, ttf > 0 {
            // TTF is the time from current level to 100%. Scale proportionally
            // for the actual percent needed (which may be less than full).
            let percentToFull = max(1, 100 - currentPercent)
            return max(1, ttf * percentNeeded / percentToFull)
        }
        // Default: ~1% per 1.5 minutes for typical MacBook
        return Int(Double(percentNeeded) * 1.5)
    }

    private func cleanUpOneTimeEntries() {
        lock.lock()
        var modified = false
        entries.removeAll { entry in
            guard entry.isOneTime && entry.enabled else { return false }
            // Remove one-time entries older than 24 hours
            if Date().timeIntervalSince(entry.createdAt) > 86400 {
                modified = true
                return true
            }
            return false
        }
        let current = entries
        lock.unlock()

        if modified {
            ScheduleEntry.saveAll(current)
        }
    }
}
