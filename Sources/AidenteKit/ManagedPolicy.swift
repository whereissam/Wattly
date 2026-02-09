import Foundation

/// Reads MDM-managed preferences from the `com.aidente.managed` domain.
/// IT administrators can deploy these via macOS configuration profiles.
///
/// Keys:
/// - `maxChargeLimit` (Int): Maximum charge limit enforced by IT
/// - `minChargeLimit` (Int): Minimum charge limit enforced by IT
/// - `disableCalibration` (Bool): Prevent calibration mode
/// - `disableDischarge` (Bool): Prevent force discharge
public struct ManagedPolicy: Sendable {
    /// Maximum charge limit enforced by IT (nil = no restriction)
    public let maxChargeLimit: Int?
    /// Minimum charge limit enforced by IT (nil = no restriction)
    public let minChargeLimit: Int?
    /// Whether calibration is disabled by IT
    public let disableCalibration: Bool
    /// Whether force discharge is disabled by IT
    public let disableDischarge: Bool

    /// Whether any managed policy is active.
    public var isManaged: Bool {
        maxChargeLimit != nil || minChargeLimit != nil
            || disableCalibration || disableDischarge
    }

    /// Load managed preferences from the `com.aidente.managed` domain.
    public static func load() -> ManagedPolicy {
        let defaults = UserDefaults(suiteName: "com.aidente.managed")
        return ManagedPolicy(
            maxChargeLimit: defaults?.object(forKey: "maxChargeLimit") as? Int,
            minChargeLimit: defaults?.object(forKey: "minChargeLimit") as? Int,
            disableCalibration: defaults?.bool(forKey: "disableCalibration") ?? false,
            disableDischarge: defaults?.bool(forKey: "disableDischarge") ?? false
        )
    }

    /// Clamp a charge limit percent to the managed range.
    public func clampPercent(_ percent: Int) -> Int {
        var clamped = percent
        if let max = maxChargeLimit { clamped = min(clamped, max) }
        if let min = minChargeLimit { clamped = Swift.max(clamped, min) }
        return clamped
    }
}
