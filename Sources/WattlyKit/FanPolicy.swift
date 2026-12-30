// Fan curve + thermal safety policy.
// Ported from smctl (https://github.com/leaperone/smctl), MIT License.
// Copyright (c) leaperone. See THIRD_PARTY_NOTICES.md.
//
// Pure, hardware-independent logic: curve interpolation, hysteresis, slew
// limiting, the thermal safety guard, and startup reconciliation. No SMC
// dependency, so this is fully unit-testable without hardware.

import Foundation

public enum FanCurveError: Error, Equatable, CustomStringConvertible {
    case invalidFanCurve(String)

    public var description: String {
        switch self {
        case .invalidFanCurve(let value):
            return "Invalid fan curve '\(value)'"
        }
    }
}

public enum FanModeValue: UInt8, Codable, Equatable, Sendable {
    case auto = 0
    case manual = 1
    case system = 3
}

// MARK: - Curve

public struct FanCurvePoint: Codable, Equatable, Sendable {
    public var temperatureCelsius: Double
    public var rpm: Double

    public init(_ temperatureCelsius: Double, _ rpm: Double) {
        self.temperatureCelsius = temperatureCelsius
        self.rpm = rpm
    }
}

public struct FanTemperatureSample: Codable, Equatable, Sendable {
    public var sensor: String
    public var celsius: Double

    public init(sensor: String, celsius: Double) {
        self.sensor = sensor
        self.celsius = celsius
    }
}

public struct FanCurve: Codable, Equatable, Sendable {
    public var name: String
    public var sensors: [String]
    public var sensorWeights: [String: Double]
    public var points: [FanCurvePoint]
    public var hysteresisCelsius: Double
    public var slewRateRPMPerSecond: Double?

    public init(
        name: String,
        sensors: [String] = [],
        sensorWeights: [String: Double] = [:],
        points: [FanCurvePoint],
        hysteresisCelsius: Double = 0,
        slewRateRPMPerSecond: Double? = nil
    ) throws {
        let sortedPoints = points.sorted { $0.temperatureCelsius < $1.temperatureCelsius }
        guard sortedPoints.count >= 2 else {
            throw FanCurveError.invalidFanCurve("\(name): at least two points are required")
        }
        for pair in zip(sortedPoints, sortedPoints.dropFirst()) where pair.0.temperatureCelsius == pair.1.temperatureCelsius {
            throw FanCurveError.invalidFanCurve("\(name): duplicate temperature point \(pair.0.temperatureCelsius)")
        }
        self.name = name
        self.sensors = sensors
        self.sensorWeights = sensorWeights.filter { $0.value > 0 }
        self.points = sortedPoints
        self.hysteresisCelsius = max(0, hysteresisCelsius)
        self.slewRateRPMPerSecond = slewRateRPMPerSecond.map { max(0, $0) }
    }

    /// Quiet preset, calibrated for Apple Silicon junction hot-spot aggregation:
    /// stay at the floor until genuinely hot, then ramp decisively.
    public static func quiet(maxRPM: Double) -> FanCurve {
        try! FanCurve(
            name: "quiet",
            points: [
                FanCurvePoint(85, 0),
                FanCurvePoint(93, maxRPM * 0.25),
                FanCurvePoint(100, maxRPM * 0.55),
                FanCurvePoint(105, maxRPM)
            ],
            hysteresisCelsius: 3,
            slewRateRPMPerSecond: 400
        )
    }

    public static func full(maxRPM: Double) -> FanCurve {
        try! FanCurve(
            name: "full",
            points: [
                FanCurvePoint(0, maxRPM),
                FanCurvePoint(105, maxRPM)
            ],
            hysteresisCelsius: 0,
            slewRateRPMPerSecond: nil
        )
    }
}

public struct FanCurveEvaluation: Codable, Equatable, Sendable {
    public var aggregatedTemperature: Double
    public var effectiveTemperature: Double
    public var unclampedRPM: Double
    public var targetRPM: Double

    public init(aggregatedTemperature: Double, effectiveTemperature: Double, unclampedRPM: Double, targetRPM: Double) {
        self.aggregatedTemperature = aggregatedTemperature
        self.effectiveTemperature = effectiveTemperature
        self.unclampedRPM = unclampedRPM
        self.targetRPM = targetRPM
    }
}

public struct FanCurveEngine: Sendable {
    public private(set) var lastEffectiveTemperature: Double?
    public private(set) var lastRPM: Double?
    public private(set) var lastEvaluationDate: Date?

    public init(lastEffectiveTemperature: Double? = nil, lastRPM: Double? = nil, lastEvaluationDate: Date? = nil) {
        self.lastEffectiveTemperature = lastEffectiveTemperature
        self.lastRPM = lastRPM
        self.lastEvaluationDate = lastEvaluationDate
    }

    public mutating func evaluate(
        curve: FanCurve,
        samples: [FanTemperatureSample],
        now: Date
    ) throws -> FanCurveEvaluation {
        let aggregated = try Self.aggregate(samples: samples, sensors: curve.sensors, weights: curve.sensorWeights)
        let effectiveTemperature: Double
        if
            let previous = lastEffectiveTemperature,
            abs(aggregated - previous) <= curve.hysteresisCelsius
        {
            effectiveTemperature = previous
        } else {
            effectiveTemperature = aggregated
        }

        let interpolated = Self.interpolate(points: curve.points, temperature: effectiveTemperature)
        let target = slewLimitedTarget(rawTarget: interpolated, slewRate: curve.slewRateRPMPerSecond, now: now)

        lastEffectiveTemperature = effectiveTemperature
        lastRPM = target
        lastEvaluationDate = now
        return FanCurveEvaluation(
            aggregatedTemperature: aggregated,
            effectiveTemperature: effectiveTemperature,
            unclampedRPM: interpolated,
            targetRPM: target
        )
    }

    public static func interpolate(points: [FanCurvePoint], temperature: Double) -> Double {
        let sorted = points.sorted { $0.temperatureCelsius < $1.temperatureCelsius }
        guard let first = sorted.first, let last = sorted.last else {
            return 0
        }
        if temperature <= first.temperatureCelsius {
            return first.rpm
        }
        if temperature >= last.temperatureCelsius {
            return last.rpm
        }
        for pair in zip(sorted, sorted.dropFirst()) {
            let lower = pair.0
            let upper = pair.1
            if temperature >= lower.temperatureCelsius, temperature <= upper.temperatureCelsius {
                let span = upper.temperatureCelsius - lower.temperatureCelsius
                guard span > 0 else {
                    return upper.rpm
                }
                let fraction = (temperature - lower.temperatureCelsius) / span
                return lower.rpm + (upper.rpm - lower.rpm) * fraction
            }
        }
        return last.rpm
    }

    public static func aggregate(
        samples: [FanTemperatureSample],
        sensors: [String] = [],
        weights: [String: Double] = [:]
    ) throws -> Double {
        let selected = samples.filter { sample in
            sensors.isEmpty || sensors.contains(sample.sensor)
        }
        guard !selected.isEmpty else {
            throw FanCurveError.invalidFanCurve("no temperature samples match configured sensors")
        }

        let positiveWeights = weights.filter { $0.value > 0 }
        if !positiveWeights.isEmpty {
            var weightedSum = 0.0
            var totalWeight = 0.0
            for sample in selected {
                guard let weight = positiveWeights[sample.sensor] else {
                    continue
                }
                weightedSum += sample.celsius * weight
                totalWeight += weight
            }
            if totalWeight > 0 {
                return weightedSum / totalWeight
            }
        }

        return selected.map(\.celsius).max() ?? 0
    }

    private func slewLimitedTarget(rawTarget: Double, slewRate: Double?, now: Date) -> Double {
        guard
            let slewRate,
            slewRate > 0,
            let lastRPM,
            let lastEvaluationDate
        else {
            return rawTarget
        }
        let maxDelta = slewRate * max(0, now.timeIntervalSince(lastEvaluationDate))
        if rawTarget > lastRPM {
            return min(rawTarget, lastRPM + maxDelta)
        }
        return max(rawTarget, lastRPM - maxDelta)
    }
}

// MARK: - Safety guard

public struct FanSafetyDecision: Equatable, Sendable {
    public var forceAuto: Bool
    public var reason: String?

    public init(forceAuto: Bool, reason: String? = nil) {
        self.forceAuto = forceAuto
        self.reason = reason
    }
}

/// Always-on thermal floor for manual fan control. Cannot be disabled.
public struct FanSafetyGuard: Codable, Equatable, Sendable {
    /// Apple Silicon junction hot-spot sensors (Tp* class) can sit above 100C under
    /// ordinary sustained load. Non-hotspot sensors keep the stricter base ceiling;
    /// Tp* sensors get a narrow allowance and still hard-trip.
    public static let defaultCeilingCelsius = 100.0
    public static let hardMaximumCeilingCelsius = 105.0
    public static let hotSpotSensorPrefix = "Tp"
    public static let hotSpotAllowanceCelsius = 10.0
    public static let hotSpotHardMaximumCeilingCelsius = 110.0
    /// The latch releases only after cooling this far below the ceiling, so a trip
    /// cannot be immediately re-armed into a hot system.
    public static let releaseHysteresisCelsius = 5.0
    /// Overheat must persist for this many consecutive ticks (1s cadence) to trip.
    /// Sensor blindness is NOT debounced: it trips immediately.
    public static let consecutiveTripsRequired = 2

    public var configuredCeilingCelsius: Double
    /// Set when the guard trips; manual fan control must be rejected while latched.
    public private(set) var isLatched: Bool
    private var consecutiveOverCeiling: Int

    public init(configuredCeilingCelsius: Double = Self.defaultCeilingCelsius, isLatched: Bool = false) {
        if configuredCeilingCelsius <= 0 {
            self.configuredCeilingCelsius = Self.defaultCeilingCelsius
        } else {
            self.configuredCeilingCelsius = min(configuredCeilingCelsius, Self.hardMaximumCeilingCelsius)
        }
        self.isLatched = isLatched
        self.consecutiveOverCeiling = 0
    }

    /// One evaluation tick. Fail-safe semantics: while a manual fan policy is active the
    /// guard is the only thermal floor, so *no readable temperature* counts as unsafe.
    public mutating func evaluate(samples: [FanTemperatureSample], manualPolicyActive: Bool) -> FanSafetyDecision {
        if isLatched, !samples.isEmpty, samples.allSatisfy({ sample in
            sample.celsius <= effectiveCeiling(for: sample) - Self.releaseHysteresisCelsius
        }) {
            isLatched = false
            consecutiveOverCeiling = 0
        }

        guard manualPolicyActive else {
            consecutiveOverCeiling = 0
            return FanSafetyDecision(forceAuto: false)
        }

        guard !samples.isEmpty else {
            isLatched = true
            consecutiveOverCeiling = 0
            return FanSafetyDecision(
                forceAuto: true,
                reason: "no readable temperature sensors while fans are under manual control"
            )
        }
        let offender = samples.compactMap { sample -> (sample: FanTemperatureSample, ceiling: Double)? in
            let ceiling = effectiveCeiling(for: sample)
            guard sample.celsius >= ceiling else { return nil }
            return (sample, ceiling)
        }.max { lhs, rhs in
            (lhs.sample.celsius - lhs.ceiling) < (rhs.sample.celsius - rhs.ceiling)
        }

        if let offender {
            consecutiveOverCeiling += 1
            if consecutiveOverCeiling >= Self.consecutiveTripsRequired {
                isLatched = true
                return FanSafetyDecision(
                    forceAuto: true,
                    reason: "temperature \(offender.sample.sensor) \(offender.sample.celsius)C held at/above safety ceiling \(offender.ceiling)C for \(consecutiveOverCeiling) consecutive checks"
                )
            }
        } else {
            consecutiveOverCeiling = 0
        }
        if isLatched {
            return FanSafetyDecision(
                forceAuto: true,
                reason: "safety latch active until temperature falls below \(configuredCeilingCelsius - Self.releaseHysteresisCelsius)C"
            )
        }
        return FanSafetyDecision(forceAuto: false)
    }

    private func effectiveCeiling(for sample: FanTemperatureSample) -> Double {
        guard sample.sensor.hasPrefix(Self.hotSpotSensorPrefix) else {
            return configuredCeilingCelsius
        }
        return min(
            configuredCeilingCelsius + Self.hotSpotAllowanceCelsius,
            Self.hotSpotHardMaximumCeilingCelsius
        )
    }
}

// MARK: - Startup reconciliation

/// Decides whether the helper, on launch, must restore system fan control because a
/// previous run (or a crash) left fans in manual/Ftst with no local policy to own them.
public struct FanStartupReconciler: Sendable {
    public init() {}

    public func shouldRestoreAuto(hasLocalManualPolicy: Bool, fanModes: [Int: UInt8], ftstValue: UInt8?) -> Bool {
        guard !hasLocalManualPolicy else {
            return false
        }
        if fanModes.values.contains(FanModeValue.manual.rawValue) {
            return true
        }
        return ftstValue == 1
    }
}
