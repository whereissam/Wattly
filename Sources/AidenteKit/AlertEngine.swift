// Declarative alert rules + edge-triggered evaluation.
//
// The edge-triggered state machine (debounce → fire → cooldown → resolve) is ported
// from smctl's PolicyEngine/AlertEngine.swift (MIT, https://github.com/leaperone/smctl).
// The conditions are adapted to Aidente's app-side metrics: thermal pressure, CPU
// throttling, and battery temperature — all readable without the helper.

import Foundation

/// What an alert rule watches.
public enum AlertMetric: String, Codable, Equatable, Sendable, CaseIterable {
    /// macOS thermal pressure reached at least the configured severity.
    case thermalPressure
    /// CPU speed limit dropped below the configured percentage (throttling).
    case cpuThrottle
    /// Battery temperature rose above the configured Celsius threshold.
    case batteryTemperature

    public var displayName: String {
        switch self {
        case .thermalPressure: return "Thermal pressure"
        case .cpuThrottle: return "CPU throttling"
        case .batteryTemperature: return "Battery temperature"
        }
    }

    /// Default threshold for a freshly created rule of this metric.
    public var defaultThreshold: Double {
        switch self {
        case .thermalPressure: return 2      // .serious (see ThermalPressure.severity)
        case .cpuThrottle: return 80         // fire when speed limit < 80%
        case .batteryTemperature: return 40  // °C
        }
    }
}

public struct AlertRule: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var metric: AlertMetric
    public var enabled: Bool
    /// Meaning depends on metric: thermal severity index, CPU speed-limit %, or °C.
    public var threshold: Double
    /// The condition must hold this long before firing (debounce).
    public var forSeconds: Double
    /// After firing, suppress re-firing for this long.
    public var cooldownSeconds: Double
    /// Emit a `.resolved` event (and notification) when the condition clears.
    public var resolve: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        metric: AlertMetric,
        enabled: Bool = true,
        threshold: Double,
        forSeconds: Double = 10,
        cooldownSeconds: Double = 300,
        resolve: Bool = false
    ) {
        self.id = id
        self.name = name
        self.metric = metric
        self.enabled = enabled
        self.threshold = threshold
        self.forSeconds = max(0, forSeconds)
        self.cooldownSeconds = max(0, cooldownSeconds)
        self.resolve = resolve
    }
}

/// The per-tick metric snapshot the engine evaluates rules against.
public struct AlertConditionInput: Equatable, Sendable {
    public var thermalPressureSeverity: Int
    public var cpuSpeedLimitPercent: Int?
    public var batteryTemperatureC: Double?

    public init(
        thermalPressureSeverity: Int = 0,
        cpuSpeedLimitPercent: Int? = nil,
        batteryTemperatureC: Double? = nil
    ) {
        self.thermalPressureSeverity = thermalPressureSeverity
        self.cpuSpeedLimitPercent = cpuSpeedLimitPercent
        self.batteryTemperatureC = batteryTemperatureC
    }
}

public enum AlertEventKind: String, Codable, Equatable, Sendable {
    case fired
    case resolved
}

public struct AlertEvent: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var ruleID: UUID
    public var ruleName: String
    public var kind: AlertEventKind
    public var metric: AlertMetric
    public var reason: String
    public var value: Double?
    public var timestamp: Date

    public init(
        id: UUID = UUID(),
        ruleID: UUID,
        ruleName: String,
        kind: AlertEventKind,
        metric: AlertMetric,
        reason: String,
        value: Double?,
        timestamp: Date
    ) {
        self.id = id
        self.ruleID = ruleID
        self.ruleName = ruleName
        self.kind = kind
        self.metric = metric
        self.reason = reason
        self.value = value
        self.timestamp = timestamp
    }
}

/// Edge-triggered alert state machine. Stateful (debounce timers, cooldown, fired latch)
/// and must be evaluated every tick so it can both fire and resolve. Pure: no I/O,
/// `now` injected for tests.
///
/// Per-rule lifecycle:
///   armed → (condition true) pending(remember start)
///         → (held ≥ for) FIRED, cooling(cooldown)
///         → (condition false) [resolve? RESOLVED] → armed
public struct AlertEngine: Equatable, Sendable {
    private struct Runtime: Equatable {
        var pendingSince: Date?
        var fired: Bool = false
        var cooldownUntil: Date?
    }

    private var runtimes: [UUID: Runtime] = [:]

    public init() {}

    public mutating func evaluate(rules: [AlertRule], input: AlertConditionInput, now: Date) -> [AlertEvent] {
        var events: [AlertEvent] = []
        var liveIDs = Set<UUID>()

        for rule in rules where rule.enabled {
            liveIDs.insert(rule.id)
            var runtime = runtimes[rule.id] ?? Runtime()
            let match = condition(rule, input: input)

            if match.active {
                if runtime.pendingSince == nil {
                    runtime.pendingSince = now
                }
                let heldLongEnough = now.timeIntervalSince(runtime.pendingSince ?? now) >= rule.forSeconds
                let cooledDown = runtime.cooldownUntil.map { now >= $0 } ?? true
                if heldLongEnough, cooledDown {
                    events.append(AlertEvent(
                        ruleID: rule.id,
                        ruleName: rule.name,
                        kind: .fired,
                        metric: rule.metric,
                        reason: match.reason,
                        value: match.value,
                        timestamp: now
                    ))
                    runtime.fired = true
                    runtime.cooldownUntil = now.addingTimeInterval(rule.cooldownSeconds)
                }
            } else {
                if runtime.fired, rule.resolve {
                    events.append(AlertEvent(
                        ruleID: rule.id,
                        ruleName: rule.name,
                        kind: .resolved,
                        metric: rule.metric,
                        reason: "\(rule.name): condition cleared",
                        value: match.value,
                        timestamp: now
                    ))
                }
                runtime.fired = false
                runtime.pendingSince = nil
            }

            runtimes[rule.id] = runtime
        }

        // Drop runtimes for rules removed/disabled so state never leaks.
        runtimes = runtimes.filter { liveIDs.contains($0.key) }
        return events
    }

    private struct Condition {
        var active: Bool
        var reason: String
        var value: Double?
    }

    private func condition(_ rule: AlertRule, input: AlertConditionInput) -> Condition {
        switch rule.metric {
        case .thermalPressure:
            let severity = input.thermalPressureSeverity
            let active = severity > 0 && severity >= Int(rule.threshold)
            return Condition(
                active: active,
                reason: "\(rule.name): thermal pressure reached \(ThermalPressureLevel.name(for: severity))",
                value: Double(severity)
            )
        case .cpuThrottle:
            guard let speed = input.cpuSpeedLimitPercent else {
                return Condition(active: false, reason: "No CPU speed data", value: nil)
            }
            let active = Double(speed) < rule.threshold
            return Condition(
                active: active,
                reason: "\(rule.name): CPU limited to \(speed)% (below \(Int(rule.threshold))%)",
                value: Double(speed)
            )
        case .batteryTemperature:
            guard let temp = input.batteryTemperatureC else {
                return Condition(active: false, reason: "No battery temperature data", value: nil)
            }
            let active = temp > rule.threshold
            return Condition(
                active: active,
                reason: String(format: "%@: battery at %.1f°C exceeds %.0f°C", rule.name, temp, rule.threshold),
                value: temp
            )
        }
    }
}

/// Maps the thermal-pressure severity index used by rule thresholds to names.
/// 0 nominal, 1 fair, 2 serious, 3 critical. (Mirrors ThermalPressure ordering.)
public enum ThermalPressureLevel {
    public static let names = ["Nominal", "Fair", "Serious", "Critical"]

    public static func name(for severity: Int) -> String {
        guard severity >= 0, severity < names.count else { return "Unknown" }
        return names[severity]
    }
}
