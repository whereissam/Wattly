import Foundation
import BatteryKit

/// A completed charging session — one contiguous period of the battery charging.
public struct ChargeSession: Codable, Sendable, Identifiable {
    public let id: UUID
    public let start: Date
    public let end: Date
    public let startPercent: Int
    public let endPercent: Int
    /// Average battery charge power over the session, in watts.
    public let avgWatts: Double
    /// Battery temperature range observed while charging (°C). 0 when unknown.
    public let minTemp: Double
    public let maxTemp: Double

    public init(id: UUID = UUID(), start: Date, end: Date, startPercent: Int,
                endPercent: Int, avgWatts: Double, minTemp: Double, maxTemp: Double) {
        self.id = id
        self.start = start
        self.end = end
        self.startPercent = startPercent
        self.endPercent = endPercent
        self.avgWatts = avgWatts
        self.minTemp = minTemp
        self.maxTemp = maxTemp
    }

    public var duration: TimeInterval { end.timeIntervalSince(start) }
    public var percentGained: Int { endPercent - startPercent }
}

/// Pure state machine that turns a stream of battery samples into completed
/// charge sessions. No disk, no singletons — fully unit-testable (mirrors the
/// `AlertEngine` approach).
public final class ChargeSessionTracker: @unchecked Sendable {

    /// A finished session is only emitted if it lasted at least this long…
    public var minDuration: TimeInterval = 60
    /// …and gained at least this much charge. Filters out brief charging blips.
    public var minPercentGain: Int = 1

    private struct InProgress {
        let start: Date
        let startPercent: Int
        var lastDate: Date
        var lastPercent: Int
        var wattsSum: Double
        var wattsCount: Int
        var minTemp: Double   // .greatestFiniteMagnitude until a valid reading
        var maxTemp: Double
    }

    private var current: InProgress?

    public init() {}

    /// Whether a session is currently being accumulated.
    public var isTracking: Bool { current != nil }

    /// Feed one sample. Returns a finalized `ChargeSession` when charging just
    /// stopped (and the session met the duration/gain thresholds), else nil.
    public func record(isCharging: Bool, percent: Int, watts: Double, temp: Double, date: Date) -> ChargeSession? {
        guard isCharging else {
            return finalize(at: date)
        }

        var session = current ?? InProgress(
            start: date, startPercent: percent,
            lastDate: date, lastPercent: percent,
            wattsSum: 0, wattsCount: 0,
            minTemp: .greatestFiniteMagnitude, maxTemp: 0
        )

        session.lastDate = date
        session.lastPercent = percent
        if watts > 0 {
            session.wattsSum += watts
            session.wattsCount += 1
        }
        if temp > 0 {
            session.minTemp = min(session.minTemp, temp)
            session.maxTemp = max(session.maxTemp, temp)
        }
        current = session
        return nil
    }

    /// Force-close any in-progress session (e.g. on AC disconnect). Returns the
    /// session if it met thresholds.
    public func finalize(at date: Date) -> ChargeSession? {
        guard let s = current else { return nil }
        current = nil

        let duration = date.timeIntervalSince(s.start)
        let gained = s.lastPercent - s.startPercent
        guard duration >= minDuration, gained >= minPercentGain else { return nil }

        let avg = s.wattsCount > 0 ? s.wattsSum / Double(s.wattsCount) : 0
        let minT = s.minTemp == .greatestFiniteMagnitude ? 0 : s.minTemp
        return ChargeSession(
            start: s.start, end: date,
            startPercent: s.startPercent, endPercent: s.lastPercent,
            avgWatts: avg, minTemp: minT, maxTemp: s.maxTemp
        )
    }
}

/// Collects and persists completed charge sessions for the Insights view.
/// Entirely local — no network, no helper.
public final class ChargeSessionLog: @unchecked Sendable {

    public static let shared = ChargeSessionLog()

    private static let retained = 100

    private let tracker = ChargeSessionTracker()
    private var sessions: [ChargeSession] = []
    private let lock = NSLock()

    private static let fileURL: URL =
        SharedContainer.sharedDirectory.appendingPathComponent("charge-sessions.json")

    private init() {
        load()
    }

    /// Feed a battery status sample on every power event.
    public func recordSample(status: BatteryStatus) {
        let watts = status.voltage * abs(status.amperage) / 1000.0

        lock.lock()
        let finished = tracker.record(
            isCharging: status.isCharging,
            percent: status.currentPercent,
            watts: watts,
            temp: status.temperature,
            date: Date()
        )
        if let finished {
            sessions.append(finished)
            if sessions.count > Self.retained {
                sessions = Array(sessions.suffix(Self.retained))
            }
            save()
        }
        lock.unlock()
    }

    /// Most recent sessions, newest first.
    public func recentSessions(count: Int = 20) -> [ChargeSession] {
        lock.lock()
        defer { lock.unlock() }
        return Array(sessions.suffix(count).reversed())
    }

    /// All recorded sessions (oldest first), for export.
    public var allSessions: [ChargeSession] {
        lock.lock()
        defer { lock.unlock() }
        return sessions
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: Self.fileURL),
              let decoded = try? JSONDecoder().decode([ChargeSession].self, from: data) else { return }
        sessions = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(sessions) {
            try? data.write(to: Self.fileURL, options: .atomic)
        }
    }
}
