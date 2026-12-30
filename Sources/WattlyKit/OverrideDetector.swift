import Foundation
#if canImport(AppKit)
import AppKit
#endif

/// Specific cause of a macOS override on charge control.
public enum OverrideCause: Sendable, Equatable {
    case optimizedChargingEnabled
    case competingApp(name: String)
    case thermalPressure(state: String)
    case powerdAssertion
    case unknown

    /// Human-readable description.
    public var title: String {
        switch self {
        case .optimizedChargingEnabled:
            return "Optimized Battery Charging is enabled"
        case .competingApp(let name):
            return "\(name) is running"
        case .thermalPressure(let state):
            return "Thermal pressure: \(state)"
        case .powerdAssertion:
            return "System power assertion active"
        case .unknown:
            return "Unknown override cause"
        }
    }

    /// Actionable fix instruction for the user.
    public var fixInstruction: String {
        switch self {
        case .optimizedChargingEnabled:
            return "Turn off in System Settings \u{2192} Battery \u{2192} Battery Health"
        case .competingApp(let name):
            return "Quit \(name) \u{2014} only one app should control charging"
        case .thermalPressure:
            return "Your Mac is hot \u{2014} charging will resume when it cools down"
        case .powerdAssertion:
            return "A system process is managing power \u{2014} this usually resolves itself"
        case .unknown:
            return "Try disabling Optimized Charging in System Settings \u{2192} Battery"
        }
    }

    /// SF Symbol icon for this cause.
    public var iconName: String {
        switch self {
        case .optimizedChargingEnabled: return "gear.badge"
        case .competingApp: return "app.badge.checkmark"
        case .thermalPressure: return "thermometer.sun.fill"
        case .powerdAssertion: return "bolt.trianglebadge.exclamationmark.fill"
        case .unknown: return "questionmark.circle"
        }
    }

    /// Color hint for UI.
    public var colorName: String {
        switch self {
        case .optimizedChargingEnabled: return "blue"
        case .competingApp: return "purple"
        case .thermalPressure: return "red"
        case .powerdAssertion: return "orange"
        case .unknown: return "yellow"
        }
    }
}

/// An override episode tracked over time.
public struct OverrideEpisode: Codable, Sendable {
    public let startDate: Date
    public var endDate: Date?
    public let detectedCauses: [String] // Stored as strings for Codable

    public var duration: TimeInterval? {
        guard let end = endDate else { return nil }
        return end.timeIntervalSince(startDate)
    }

    public var durationDescription: String {
        guard let dur = duration else { return "ongoing" }
        let minutes = Int(dur / 60)
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        let mins = minutes % 60
        return mins > 0 ? "\(hours)h \(mins)m" : "\(hours)h"
    }
}

/// Detects specific causes of macOS overriding Wattly's charge control.
public final class OverrideDetector: @unchecked Sendable {

    public static let shared = OverrideDetector()

    /// Known competing battery management apps.
    private static let competingApps = [
        "AlDente", "BatFi", "Battery Toolkit", "FruitJuice",
        "Charge Limiter", "JEOC Smart Battery", "Batteries"
    ]

    private let lock = NSLock()
    private var _currentEpisode: OverrideEpisode?

    private init() {}

    // MARK: - Detection

    /// Run all checks and return detected causes.
    public func detect() -> [OverrideCause] {
        var causes: [OverrideCause] = []

        // macOS's own report of Optimized Charging holding the battery right
        // now, with the preference as a fallback where it can't be read.
        let engaged = SystemChargeLimit.shared.optimizedChargingState?.engaged
        if engaged ?? isOptimizedChargingEnabled() {
            causes.append(.optimizedChargingEnabled)
        }

        for app in detectCompetingApps() {
            causes.append(.competingApp(name: app))
        }

        if let thermalCause = detectThermalPressure() {
            causes.append(thermalCause)
        }

        if causes.isEmpty {
            causes.append(.unknown)
        }

        return causes
    }

    // MARK: - Optimized Charging

    private func isOptimizedChargingEnabled() -> Bool {
        // Read from com.apple.smartcharging domain using CFPreferences
        // to avoid the TCC "access data from other apps" prompt.
        let value = CFPreferencesCopyAppValue(
            "OptimizedBatteryChargingEnabled" as CFString,
            "com.apple.smartcharging" as CFString
        )
        guard let val = value else {
            // Key absent → assume enabled (macOS default)
            return true
        }
        return (val as? Bool) ?? true
    }

    // MARK: - Competing Apps

    private func detectCompetingApps() -> [String] {
        #if canImport(AppKit)
        let workspace = NSWorkspace.shared
        let runningApps = workspace.runningApplications
        var found: [String] = []

        for app in runningApps {
            guard let name = app.localizedName else { continue }
            for competitor in Self.competingApps {
                if name.localizedCaseInsensitiveContains(competitor) {
                    found.append(name)
                    break
                }
            }
        }

        return found
        #else
        return []
        #endif
    }

    // MARK: - Thermal Pressure

    private func detectThermalPressure() -> OverrideCause? {
        let state = ProcessInfo.processInfo.thermalState
        switch state {
        case .serious:
            return .thermalPressure(state: "Serious")
        case .critical:
            return .thermalPressure(state: "Critical")
        default:
            return nil
        }
    }

    // MARK: - Episode Tracking

    /// Start tracking an override episode.
    public func startEpisode(causes: [OverrideCause]) {
        lock.lock()
        if _currentEpisode == nil {
            _currentEpisode = OverrideEpisode(
                startDate: Date(),
                detectedCauses: causes.map(\.title)
            )
        }
        lock.unlock()
    }

    /// End the current override episode and return it.
    @discardableResult
    public func endEpisode() -> OverrideEpisode? {
        lock.lock()
        guard var episode = _currentEpisode else {
            lock.unlock()
            return nil
        }
        episode.endDate = Date()
        _currentEpisode = nil
        lock.unlock()
        return episode
    }

    /// Get the current active episode, if any.
    public var currentEpisode: OverrideEpisode? {
        lock.lock()
        defer { lock.unlock() }
        return _currentEpisode
    }
}
