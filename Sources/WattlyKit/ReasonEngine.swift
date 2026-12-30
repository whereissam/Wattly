import Foundation

/// A single reason explaining why the current charging state is what it is.
public enum ChargeReason: Sendable, Codable, Equatable {
    case userLimitReached(limit: Int)
    case sailingRangeActive(upper: Int, lower: Int)
    case heatProtectionTriggered(temp: Double, threshold: Double)
    case macOSOverrideDetected
    case macOSOverrideNotDetected
    case scheduleActive(name: String)
    case topUpActive(expiresDescription: String?)
    case calibrationPhase(description: String)
    case overrideExpired
    case manualPause
    case dischargingToLimit(target: Int)
    case temperatureNormal(temp: Double)
    case chargingTowardLimit(current: Int, limit: Int)
    case noLimitSet
    case helperNotInstalled
    case readOnlyMode
    case controlDisabled

    /// Human-readable description for display in the popover.
    public var localizedDescription: String {
        switch self {
        case .userLimitReached(let limit):
            return String(localized: "User limit reached (\(limit)%)")
        case .sailingRangeActive(let upper, let lower):
            return String(localized: "Sailing in range \(lower)%–\(upper)%")
        case .heatProtectionTriggered(let temp, let threshold):
            return String(format: String(localized: "Battery temperature %.1f°C exceeds %.0f°C threshold"), temp, threshold)
        case .macOSOverrideDetected:
            return String(localized: "macOS may be overriding charge control")
        case .macOSOverrideNotDetected:
            return String(localized: "macOS override not detected")
        case .scheduleActive(let name):
            return String(localized: "Schedule active: \(name)")
        case .topUpActive(let expires):
            if let expires {
                return String(localized: "Top-up active — \(expires)")
            }
            return String(localized: "Top-up active — reverts on unplug")
        case .calibrationPhase(let desc):
            return String(localized: "Calibration: \(desc)")
        case .overrideExpired:
            return String(localized: "Override expired, limit restored")
        case .manualPause:
            return String(localized: "Charging manually paused")
        case .dischargingToLimit(let target):
            return String(localized: "Discharging to \(target)%")
        case .temperatureNormal(let temp):
            return String(format: String(localized: "Battery temperature: %.1f°C (normal)"), temp)
        case .chargingTowardLimit(let current, let limit):
            return String(localized: "Charging \(current)% → \(limit)%")
        case .noLimitSet:
            return String(localized: "No charge limit set")
        case .helperNotInstalled:
            return String(localized: "Helper not installed — monitoring only")
        case .readOnlyMode:
            return String(localized: "Read-only mode")
        case .controlDisabled:
            return String(localized: "Charge control disabled")
        }
    }

    /// Optional actionable suggestion for the user.
    public var suggestion: String? {
        switch self {
        case .macOSOverrideDetected:
            return String(localized: "Check System Settings → Battery")
        case .heatProtectionTriggered:
            return String(localized: "Consider improving airflow")
        case .helperNotInstalled:
            return String(localized: "Install the helper in General → Install Helper")
        default:
            return nil
        }
    }
}

/// Produces a list of `ChargeReason`s describing the current charging state.
/// This is the "explanation layer" that turns internal state into user-facing transparency.
public struct ReasonEngine: Sendable {

    public init() {}

    /// Build reasons from the current state snapshot.
    public func reasons(
        controlState: ChargeControlState?,
        batteryPercent: Int?,
        temperature: Double?,
        isCharging: Bool?,
        hasOverride: Bool,
        overrideDescription: String?,
        activeScheduleName: String?,
        isCalibrating: Bool,
        calibrationDescription: String?,
        helperInstalled: Bool,
        chargeControlEnabled: Bool
    ) -> [ChargeReason] {
        var result: [ChargeReason] = []

        // No helper / not enabled
        guard chargeControlEnabled else {
            if !helperInstalled {
                result.append(.helperNotInstalled)
            } else {
                result.append(.controlDisabled)
            }
            return result
        }

        guard let state = controlState else {
            result.append(.controlDisabled)
            return result
        }

        // Primary reason based on inhibit state
        if isCalibrating, let desc = calibrationDescription {
            result.append(.calibrationPhase(description: desc))
        } else if hasOverride {
            result.append(.topUpActive(expiresDescription: overrideDescription))
        } else if let scheduleName = activeScheduleName {
            result.append(.scheduleActive(name: scheduleName))
        } else if state.isDischarging {
            result.append(.dischargingToLimit(target: state.limitPercent))
        } else if state.isHeatProtectionActive, let temp = temperature {
            result.append(.heatProtectionTriggered(
                temp: temp,
                threshold: 35.0 // Will be overridden by actual value
            ))
        } else if state.isInhibiting {
            if state.sailingModeEnabled {
                result.append(.sailingRangeActive(
                    upper: state.sailingUpperLimit,
                    lower: state.sailingLowerLimit
                ))
            } else {
                result.append(.userLimitReached(limit: state.limitPercent))
            }
        } else if state.limitPercent >= 100 {
            result.append(.noLimitSet)
        } else if let current = batteryPercent {
            result.append(.chargingTowardLimit(current: current, limit: state.limitPercent))
        }

        // Secondary: temperature context
        if let temp = temperature, !state.isHeatProtectionActive {
            if temp < 35.0 {
                result.append(.temperatureNormal(temp: temp))
            }
        }

        // Secondary: confidence / macOS override
        if state.confidence == .degraded {
            result.append(.macOSOverrideDetected)
        } else if state.isInhibiting || state.isDischarging {
            result.append(.macOSOverrideNotDetected)
        }

        return result
    }

    /// One-line summary for the most important reason.
    public func primarySummary(from reasons: [ChargeReason]) -> String {
        reasons.first?.localizedDescription ?? "Monitoring"
    }

    /// Build a notification body string from reasons.
    public func notificationBody(from reasons: [ChargeReason]) -> String {
        reasons.prefix(2).map(\.localizedDescription).joined(separator: " \u{2014} ")
    }
}
