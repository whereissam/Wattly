import Foundation

/// Temporary charge override that sets the limit to 100% for a fixed duration.
public struct ChargeOverride: Codable, Sendable {
    public let expiresAt: Date
    public let previousLimit: Int

    public init(expiresAt: Date, previousLimit: Int) {
        self.expiresAt = expiresAt
        self.previousLimit = previousLimit
    }

    public var isExpired: Bool {
        Date() >= expiresAt
    }

    public var remainingDescription: String {
        let remaining = expiresAt.timeIntervalSinceNow
        guard remaining > 0 else { return "Expired" }
        let hours = Int(remaining) / 3600
        let minutes = (Int(remaining) % 3600) / 60
        if hours > 0 {
            return "\(hours)h \(minutes)m remaining"
        } else {
            return "\(minutes)m remaining"
        }
    }

    // MARK: - Persistence

    private static let fileURL: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("Aidente", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("charge-override.json")
    }()

    public static func load() -> ChargeOverride? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(ChargeOverride.self, from: data)
    }

    public func save() {
        if let data = try? JSONEncoder().encode(self) {
            try? data.write(to: Self.fileURL, options: .atomic)
        }
    }

    public static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
