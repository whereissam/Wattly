import Foundation

/// A user-facing timeline event derived from internal state changes.
public struct TimelineEvent: Codable, Sendable, Identifiable {
    public let id: UUID
    public let date: Date
    public let kind: Kind
    public let title: String
    public let subtitle: String?

    public enum Kind: String, Codable, Sendable {
        case chargingStarted
        case chargingPaused
        case chargingResumed
        case limitReached
        case heatProtectionTriggered
        case heatProtectionCleared
        case macOSOverrideDetected
        case macOSOverrideCleared
        case scheduleActivated
        case scheduleDeactivated
        case topUpStarted
        case topUpReverted
        case calibrationPhase
        case dischargingStarted
        case dischargingStopped
        case controlStarted
        case controlStopped
    }

    /// SF Symbol name for this event kind.
    public var iconName: String {
        switch kind {
        case .chargingStarted, .chargingResumed: return "bolt.fill"
        case .chargingPaused, .limitReached: return "pause.circle.fill"
        case .heatProtectionTriggered: return "thermometer.sun.fill"
        case .heatProtectionCleared: return "thermometer.snowflake"
        case .macOSOverrideDetected: return "exclamationmark.triangle.fill"
        case .macOSOverrideCleared: return "checkmark.shield.fill"
        case .scheduleActivated: return "calendar.badge.clock"
        case .scheduleDeactivated: return "calendar"
        case .topUpStarted: return "arrow.up.circle.fill"
        case .topUpReverted: return "arrow.uturn.down.circle.fill"
        case .calibrationPhase: return "arrow.triangle.2.circlepath"
        case .dischargingStarted: return "arrow.down.circle.fill"
        case .dischargingStopped: return "stop.circle.fill"
        case .controlStarted: return "power"
        case .controlStopped: return "power.circle"
        }
    }

    /// Color hint for UI rendering.
    public var colorName: String {
        switch kind {
        case .chargingStarted, .chargingResumed: return "green"
        case .chargingPaused, .limitReached: return "blue"
        case .heatProtectionTriggered: return "red"
        case .heatProtectionCleared: return "green"
        case .macOSOverrideDetected: return "yellow"
        case .macOSOverrideCleared: return "green"
        case .scheduleActivated, .scheduleDeactivated: return "blue"
        case .topUpStarted: return "blue"
        case .topUpReverted: return "blue"
        case .calibrationPhase: return "orange"
        case .dischargingStarted: return "orange"
        case .dischargingStopped: return "green"
        case .controlStarted: return "green"
        case .controlStopped: return "gray"
        }
    }

    public init(kind: Kind, title: String, subtitle: String? = nil, date: Date = Date()) {
        self.id = UUID()
        self.date = date
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
    }
}

/// Persists user-facing timeline events to disk. Thread-safe.
/// Keeps last 30 days of events, rotated on write.
public final class TimelineStore: @unchecked Sendable {

    public static let shared = TimelineStore()

    private var events: [TimelineEvent] = []
    private let lock = NSLock()
    private let fileURL: URL
    private let maxAgeDays: Int = 30

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("Aidente", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("timeline.json")
        self.events = Self.load(from: fileURL)
    }

    // MARK: - Public API

    /// Record a new timeline event.
    public func record(_ event: TimelineEvent) {
        lock.lock()
        events.append(event)
        pruneOldEvents()
        let snapshot = events
        lock.unlock()
        save(snapshot)
    }

    /// Record a new event with convenience parameters.
    public func record(kind: TimelineEvent.Kind, title: String, subtitle: String? = nil) {
        record(TimelineEvent(kind: kind, title: title, subtitle: subtitle))
    }

    /// Get the most recent N events (newest first).
    public func recentEvents(count: Int = 50) -> [TimelineEvent] {
        lock.lock()
        let result = Array(events.suffix(count).reversed())
        lock.unlock()
        return result
    }

    /// Get all events, newest first.
    public func allEvents() -> [TimelineEvent] {
        lock.lock()
        let result = events.reversed() as [TimelineEvent]
        lock.unlock()
        return Array(result)
    }

    /// Get events grouped by day (for timeline UI).
    public func eventsByDay(limit: Int = 200) -> [(date: Date, events: [TimelineEvent])] {
        let recent = recentEvents(count: limit)
        let calendar = Calendar.current
        var grouped: [Date: [TimelineEvent]] = [:]
        for event in recent {
            let dayStart = calendar.startOfDay(for: event.date)
            grouped[dayStart, default: []].append(event)
        }
        return grouped.sorted { $0.key > $1.key }
            .map { (date: $0.key, events: $0.value) }
    }

    // MARK: - Private

    private func pruneOldEvents() {
        let cutoff = Calendar.current.date(byAdding: .day, value: -maxAgeDays, to: Date()) ?? Date()
        events.removeAll { $0.date < cutoff }
    }

    private func save(_ events: [TimelineEvent]) {
        DispatchQueue.global(qos: .utility).async { [fileURL] in
            guard let data = try? JSONEncoder().encode(events) else { return }
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    private static func load(from url: URL) -> [TimelineEvent] {
        guard let data = try? Data(contentsOf: url),
              let events = try? JSONDecoder().decode([TimelineEvent].self, from: data) else {
            return []
        }
        return events
    }
}
