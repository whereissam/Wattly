import Foundation

/// Temporary charge override that sets the limit to 100%.
/// Supports timed overrides (expire after N hours) and "until unplug" overrides
/// (revert when AC is disconnected).
public struct ChargeOverride: Codable, Sendable {
    public enum Mode: String, Codable, Sendable {
        /// Expires at a specific date.
        case timed
        /// Expires when AC power is disconnected.
        case untilUnplug
    }

    public let mode: Mode
    public let expiresAt: Date?
    public let previousLimit: Int
    /// Set for a learned top-up: when the Mac is usually unplugged. Such an
    /// override also ends on unplug, and expires a while after this time.
    public var readyBy: Date?

    /// A top-up Wattly started from the learned unplug pattern.
    public var isLearned: Bool { readyBy != nil }

    /// Ends when AC power is disconnected (until-unplug and learned top-ups).
    public var endsOnUnplug: Bool { mode == .untilUnplug || isLearned }

    /// Create a timed override.
    public init(expiresAt: Date, previousLimit: Int) {
        self.mode = .timed
        self.expiresAt = expiresAt
        self.previousLimit = previousLimit
    }

    /// Create a learned top-up: full by `readyBy`, back to the limit on unplug
    /// or 90 minutes after `readyBy`, whichever comes first.
    public init(readyBy: Date, previousLimit: Int) {
        self.mode = .timed
        self.expiresAt = readyBy.addingTimeInterval(90 * 60)
        self.previousLimit = previousLimit
        self.readyBy = readyBy
    }

    /// Create an "until unplug" override.
    public init(untilUnplug previousLimit: Int) {
        self.mode = .untilUnplug
        self.expiresAt = nil
        self.previousLimit = previousLimit
    }

    public var isExpired: Bool {
        switch mode {
        case .timed:
            guard let expiresAt else { return true }
            return Date() >= expiresAt
        case .untilUnplug:
            return false // Expiry handled by AC disconnect logic
        }
    }

    public var remainingDescription: String {
        switch mode {
        case .timed:
            guard let expiresAt else { return "Expired" }
            let remaining = expiresAt.timeIntervalSinceNow
            guard remaining > 0 else { return "Expired" }
            let hours = Int(remaining) / 3600
            let minutes = (Int(remaining) % 3600) / 60
            if hours > 0 {
                return "\(hours)h \(minutes)m remaining"
            } else {
                return "\(minutes)m remaining"
            }
        case .untilUnplug:
            return "Until unplugged"
        }
    }

    // MARK: - Persistence

    private static let fileURL: URL = {
        let appSupport = try! FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        )
        let dir = appSupport.appendingPathComponent("Wattly", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("charge-override.json")
    }()

    public static func load() -> ChargeOverride? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(ChargeOverride.self, from: data)
    }

    public func save() {
        if let data = try? JSONEncoder().encode(self) {
            SharedContainer.write(data, to: Self.fileURL)
        }
    }

    public static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
