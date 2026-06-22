import Foundation

/// The fan control policy the helper enforces. Shared between app and helper over XPC.
public enum FanControlPolicy: Codable, Equatable, Sendable {
    /// System (macOS / SMC firmware) controls the fans. The default and safe state.
    case auto
    /// Hold every fan at a fixed RPM target.
    case manual(rpm: Double)
    /// Drive fans from a temperature → RPM curve, re-evaluated each tick.
    case curve(FanCurve)

    /// Whether this policy takes fans out of system control (i.e. the safety guard applies).
    public var isManualControl: Bool {
        switch self {
        case .auto: return false
        case .manual, .curve: return true
        }
    }

    public var label: String {
        switch self {
        case .auto: return "auto"
        case .manual(let rpm): return "manual(\(Int(rpm)))"
        case .curve(let curve): return "curve(\(curve.name))"
        }
    }
}

/// A point-in-time view of fan state for the UI. Encoded by the helper, decoded by the app.
public struct FanInfoSnapshot: Codable, Sendable {
    public var capabilities: FanCapabilities
    public var fans: [FanStatus]
    public var temperatures: [FanTemperatureSample]
    public var aggregatedTemperature: Double?
    public var safetyLatched: Bool
    public var safetyReason: String?
    public var policy: FanControlPolicy

    public init(
        capabilities: FanCapabilities,
        fans: [FanStatus],
        temperatures: [FanTemperatureSample],
        aggregatedTemperature: Double?,
        safetyLatched: Bool,
        safetyReason: String?,
        policy: FanControlPolicy
    ) {
        self.capabilities = capabilities
        self.fans = fans
        self.temperatures = temperatures
        self.aggregatedTemperature = aggregatedTemperature
        self.safetyLatched = safetyLatched
        self.safetyReason = safetyReason
        self.policy = policy
    }
}
