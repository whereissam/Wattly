import Foundation

public extension ThermalPressure {
    /// Severity index used by alert thresholds: nominal 0, fair 1, serious 2, critical 3.
    /// Unknown maps to 0 so it never trips a pressure rule.
    var severity: Int {
        switch self {
        case .nominal: return 0
        case .fair: return 1
        case .serious: return 2
        case .critical: return 3
        case .unknown: return 0
        }
    }
}

/// Persists alert rules as JSON in UserDefaults. Seeds sensible defaults on first use.
public enum AlertRulesStore {
    private static let key = "alertRules"

    public static func load(from defaults: UserDefaults = .standard) -> [AlertRule] {
        guard
            let data = defaults.data(forKey: key),
            let rules = try? JSONDecoder().decode([AlertRule].self, from: data)
        else {
            return defaultRules
        }
        return rules
    }

    public static func save(_ rules: [AlertRule], to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(rules) else { return }
        defaults.set(data, forKey: key)
    }

    public static var defaultRules: [AlertRule] {
        [
            AlertRule(
                name: "Thermal pressure serious",
                metric: .thermalPressure,
                threshold: 2,
                forSeconds: 15,
                cooldownSeconds: 600,
                resolve: true
            ),
            AlertRule(
                name: "CPU throttled",
                metric: .cpuThrottle,
                threshold: 80,
                forSeconds: 30,
                cooldownSeconds: 600,
                resolve: false
            ),
            AlertRule(
                name: "Battery hot",
                metric: .batteryTemperature,
                threshold: 40,
                forSeconds: 30,
                cooldownSeconds: 900,
                resolve: false
            )
        ]
    }
}
