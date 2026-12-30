import Foundation

/// Day of the week for scheduling.
public enum Weekday: Int, Codable, CaseIterable, Sendable, Identifiable, Comparable {
    case sunday = 1
    case monday = 2
    case tuesday = 3
    case wednesday = 4
    case thursday = 5
    case friday = 6
    case saturday = 7

    public var id: Int { rawValue }

    public var shortName: String {
        switch self {
        case .sunday: return "Sun"
        case .monday: return "Mon"
        case .tuesday: return "Tue"
        case .wednesday: return "Wed"
        case .thursday: return "Thu"
        case .friday: return "Fri"
        case .saturday: return "Sat"
        }
    }

    public var initial: String {
        String(shortName.prefix(1))
    }

    public static func < (lhs: Weekday, rhs: Weekday) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// Current weekday from the system calendar.
    public static var today: Weekday {
        Weekday(rawValue: Calendar.current.component(.weekday, from: Date()))!
    }
}

/// Schedule mode.
public enum ScheduleMode: String, Codable, Sendable {
    /// Charge to targetPercent during startTime–endTime window.
    case window
    /// Have battery at targetPercent by endTime, starting as late as possible.
    case readyBy
}

/// A single charge schedule entry.
public struct ScheduleEntry: Codable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var enabled: Bool
    public var mode: ScheduleMode
    public var days: Set<Weekday>
    public var startTime: DateComponents   // hour + minute (window mode start)
    public var endTime: DateComponents     // hour + minute (window end / readyBy target)
    public var targetPercent: Int          // charge to this during window
    public var outsidePercent: Int         // limit outside window
    public var isOneTime: Bool             // auto-delete after firing
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        enabled: Bool = true,
        mode: ScheduleMode = .window,
        days: Set<Weekday>,
        startTime: DateComponents = DateComponents(hour: 22, minute: 0),
        endTime: DateComponents = DateComponents(hour: 8, minute: 0),
        targetPercent: Int = 100,
        outsidePercent: Int = 80,
        isOneTime: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.enabled = enabled
        self.mode = mode
        self.days = days
        self.startTime = startTime
        self.endTime = endTime
        self.targetPercent = targetPercent
        self.outsidePercent = outsidePercent
        self.isOneTime = isOneTime
        self.createdAt = createdAt
    }

    /// Human-readable time string from DateComponents.
    public static func formatTime(_ dc: DateComponents) -> String {
        let h = dc.hour ?? 0
        let m = dc.minute ?? 0
        return String(format: "%d:%02d", h, m)
    }
}

// MARK: - Persistence

extension ScheduleEntry {
    private static var fileURL: URL {
        let appSupport = try! FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        )
        let dir = appSupport.appendingPathComponent("Wattly", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("schedules.json")
    }

    public static func loadAll() -> [ScheduleEntry] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? JSONDecoder().decode([ScheduleEntry].self, from: data)) ?? []
    }

    public static func saveAll(_ entries: [ScheduleEntry]) {
        let data = try? JSONEncoder().encode(entries)
        if let data { SharedContainer.write(data, to: fileURL) }
    }
}
