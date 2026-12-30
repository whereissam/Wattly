import Foundation

/// Cross-process state that the main app writes and the widget extension reads.
/// Persisted to `widget-state.json` in the shared App Group container.
public struct WidgetSharedState: Codable, Sendable {
    public var chargeLimitPercent: Int
    public var chargeControlEnabled: Bool
    public var lastCalibrationDate: Date?
    public var isHeatProtectionActive: Bool
    public var isInhibiting: Bool
    public var isDischarging: Bool
    public var controlStateDescription: String?
    public var confidenceDegraded: Bool
    public var batteryAge: String?
    public var updatedAt: Date
    // Optional so state files written by older versions still decode.
    /// A top-up (to 100%) is active.
    public var topUpActive: Bool?
    /// Automatic Discharge is turned on.
    public var dischargeEnabled: Bool?
    /// This Mac can discharge while plugged in.
    public var supportsDischarge: Bool?

    public init(
        chargeLimitPercent: Int = 80,
        chargeControlEnabled: Bool = false,
        lastCalibrationDate: Date? = nil,
        isHeatProtectionActive: Bool = false,
        isInhibiting: Bool = false,
        isDischarging: Bool = false,
        controlStateDescription: String? = nil,
        confidenceDegraded: Bool = false,
        batteryAge: String? = nil,
        updatedAt: Date = .now
    ) {
        self.chargeLimitPercent = chargeLimitPercent
        self.chargeControlEnabled = chargeControlEnabled
        self.lastCalibrationDate = lastCalibrationDate
        self.isHeatProtectionActive = isHeatProtectionActive
        self.isInhibiting = isInhibiting
        self.isDischarging = isDischarging
        self.controlStateDescription = controlStateDescription
        self.confidenceDegraded = confidenceDegraded
        self.batteryAge = batteryAge
        self.updatedAt = updatedAt
    }

    // MARK: - Persistence

    private static let fileName = "widget-state.json"

    private static let fileURL: URL =
        SharedContainer.sharedDirectory.appendingPathComponent(fileName)

    public func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(self) else { return }
        SharedContainer.write(data, to: Self.fileURL)
    }

    public static func load() -> WidgetSharedState? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? decoder.decode(WidgetSharedState.self, from: data)
    }
}
