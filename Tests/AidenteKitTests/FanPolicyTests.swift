// Ported from smctl (https://github.com/leaperone/smctl), MIT License.

import XCTest
@testable import AidenteKit

final class FanCurveEngineTests: XCTestCase {
    func testLinearInterpolationAndClamping() throws {
        let curve = try FanCurve(
            name: "custom",
            points: [
                FanCurvePoint(50, 1000),
                FanCurvePoint(70, 3000),
                FanCurvePoint(90, 5000)
            ]
        )

        XCTAssertEqual(FanCurveEngine.interpolate(points: curve.points, temperature: 40), 1000, accuracy: 0.01)
        XCTAssertEqual(FanCurveEngine.interpolate(points: curve.points, temperature: 60), 2000, accuracy: 0.01)
        XCTAssertEqual(FanCurveEngine.interpolate(points: curve.points, temperature: 80), 4000, accuracy: 0.01)
        XCTAssertEqual(FanCurveEngine.interpolate(points: curve.points, temperature: 100), 5000, accuracy: 0.01)
    }

    func testAggregationDefaultsToMaxAndSupportsWeights() throws {
        let samples = [
            FanTemperatureSample(sensor: "cpu", celsius: 80),
            FanTemperatureSample(sensor: "gpu", celsius: 60),
            FanTemperatureSample(sensor: "ambient", celsius: 30)
        ]

        XCTAssertEqual(try FanCurveEngine.aggregate(samples: samples, sensors: ["cpu", "gpu"]), 80)
        XCTAssertEqual(
            try FanCurveEngine.aggregate(samples: samples, sensors: ["cpu", "gpu"], weights: ["cpu": 0.25, "gpu": 0.75]),
            65,
            accuracy: 0.01
        )
    }

    func testHysteresisIsBidirectionalDeadZone() throws {
        let curve = try FanCurve(
            name: "custom",
            points: [
                FanCurvePoint(50, 1000),
                FanCurvePoint(70, 3000)
            ],
            hysteresisCelsius: 3
        )
        var engine = FanCurveEngine()
        let first = try engine.evaluate(curve: curve, samples: [FanTemperatureSample(sensor: "cpu", celsius: 60)], now: Date(timeIntervalSince1970: 0))
        let insideUp = try engine.evaluate(curve: curve, samples: [FanTemperatureSample(sensor: "cpu", celsius: 62.9)], now: Date(timeIntervalSince1970: 1))
        let outsideUp = try engine.evaluate(curve: curve, samples: [FanTemperatureSample(sensor: "cpu", celsius: 63.1)], now: Date(timeIntervalSince1970: 2))
        let insideDown = try engine.evaluate(curve: curve, samples: [FanTemperatureSample(sensor: "cpu", celsius: 60.2)], now: Date(timeIntervalSince1970: 3))
        let outsideDown = try engine.evaluate(curve: curve, samples: [FanTemperatureSample(sensor: "cpu", celsius: 59)], now: Date(timeIntervalSince1970: 4))

        XCTAssertEqual(first.effectiveTemperature, 60, accuracy: 0.01)
        XCTAssertEqual(insideUp.effectiveTemperature, 60, accuracy: 0.01)
        XCTAssertEqual(outsideUp.effectiveTemperature, 63.1, accuracy: 0.01)
        XCTAssertEqual(insideDown.effectiveTemperature, 63.1, accuracy: 0.01)
        XCTAssertEqual(outsideDown.effectiveTemperature, 59, accuracy: 0.01)
    }

    func testSlewRateLimitsRpmChangesPerSecondInBothDirections() throws {
        let curve = try FanCurve(
            name: "custom",
            points: [
                FanCurvePoint(50, 1000),
                FanCurvePoint(90, 5000)
            ],
            slewRateRPMPerSecond: 500
        )
        var engine = FanCurveEngine()
        let start = Date(timeIntervalSince1970: 0)

        let first = try engine.evaluate(curve: curve, samples: [FanTemperatureSample(sensor: "cpu", celsius: 50)], now: start)
        let up = try engine.evaluate(curve: curve, samples: [FanTemperatureSample(sensor: "cpu", celsius: 90)], now: start.addingTimeInterval(2))
        let down = try engine.evaluate(curve: curve, samples: [FanTemperatureSample(sensor: "cpu", celsius: 50)], now: start.addingTimeInterval(3))

        XCTAssertEqual(first.targetRPM, 1000, accuracy: 0.01)
        XCTAssertEqual(up.unclampedRPM, 5000, accuracy: 0.01)
        XCTAssertEqual(up.targetRPM, 2000, accuracy: 0.01)
        XCTAssertEqual(down.unclampedRPM, 1000, accuracy: 0.01)
        XCTAssertEqual(down.targetRPM, 1500, accuracy: 0.01)
    }

    func testCurveRequiresAtLeastTwoPoints() {
        XCTAssertThrowsError(try FanCurve(name: "x", points: [FanCurvePoint(50, 1000)]))
    }
}

final class FanSafetyGuardTests: XCTestCase {
    func testCeilingClampAndSustainedTrip() {
        var defaultGuard = FanSafetyGuard()  // ceiling 100
        XCTAssertFalse(defaultGuard.evaluate(samples: [sample(99.9)], manualPolicyActive: true).forceAuto)
        XCTAssertFalse(defaultGuard.evaluate(samples: [sample(100)], manualPolicyActive: true).forceAuto)
        XCTAssertTrue(defaultGuard.evaluate(samples: [sample(100)], manualPolicyActive: true).forceAuto)

        var clamped = FanSafetyGuard(configuredCeilingCelsius: 120)
        XCTAssertEqual(clamped.configuredCeilingCelsius, 105)
        XCTAssertFalse(clamped.evaluate(samples: [sample(105)], manualPolicyActive: true).forceAuto)
        XCTAssertTrue(clamped.evaluate(samples: [sample(105)], manualPolicyActive: true).forceAuto)
    }

    func testAppleSiliconHotspotSensorsHaveDedicatedCeiling() {
        var guardrail = FanSafetyGuard()
        XCTAssertFalse(guardrail.evaluate(samples: [sample(105.859375, sensor: "Tp3P")], manualPolicyActive: true).forceAuto)
        XCTAssertFalse(guardrail.evaluate(samples: [sample(105.859375, sensor: "Tp3P")], manualPolicyActive: true).forceAuto)
        XCTAssertFalse(guardrail.isLatched)
    }

    func testAppleSiliconHotspotSensorsStillTripAtHardCeiling() {
        var guardrail = FanSafetyGuard()
        XCTAssertFalse(guardrail.evaluate(samples: [sample(110, sensor: "Tp3P")], manualPolicyActive: true).forceAuto)
        let decision = guardrail.evaluate(samples: [sample(110, sensor: "Tp3P")], manualPolicyActive: true)
        XCTAssertTrue(decision.forceAuto)
        XCTAssertTrue(guardrail.isLatched)
        XCTAssertTrue(decision.reason?.contains("Tp3P") ?? false)
        XCTAssertTrue(decision.reason?.contains("110") ?? false)
    }

    func testNonHotspotSensorsKeepBaseCeiling() {
        var guardrail = FanSafetyGuard()
        XCTAssertFalse(guardrail.evaluate(samples: [sample(100, sensor: "TC0P")], manualPolicyActive: true).forceAuto)
        XCTAssertTrue(guardrail.evaluate(samples: [sample(100, sensor: "TC0P")], manualPolicyActive: true).forceAuto)
        XCTAssertTrue(guardrail.isLatched)
    }

    func testTransientSpikeDoesNotTrip() {
        var guardrail = FanSafetyGuard()
        XCTAssertFalse(guardrail.evaluate(samples: [sample(101)], manualPolicyActive: true).forceAuto)
        XCTAssertFalse(guardrail.evaluate(samples: [sample(90)], manualPolicyActive: true).forceAuto)
        XCTAssertFalse(guardrail.evaluate(samples: [sample(101)], manualPolicyActive: true).forceAuto)
        XCTAssertFalse(guardrail.isLatched)
    }

    func testBlindManualControlIsUnsafe() {
        var guardrail = FanSafetyGuard()
        let decision = guardrail.evaluate(samples: [], manualPolicyActive: true)
        XCTAssertTrue(decision.forceAuto)
        XCTAssertTrue(guardrail.isLatched)
    }

    func testEmptySamplesWithoutManualPolicyDoesNothing() {
        var guardrail = FanSafetyGuard()
        let decision = guardrail.evaluate(samples: [], manualPolicyActive: false)
        XCTAssertFalse(decision.forceAuto)
        XCTAssertFalse(guardrail.isLatched)
    }

    func testLatchHoldsUntilCooledBelowReleaseThreshold() {
        var guardrail = FanSafetyGuard()  // ceiling 100, release at 95
        XCTAssertFalse(guardrail.evaluate(samples: [sample(101)], manualPolicyActive: true).forceAuto)
        XCTAssertTrue(guardrail.evaluate(samples: [sample(101)], manualPolicyActive: true).forceAuto)
        XCTAssertTrue(guardrail.isLatched)
        XCTAssertTrue(guardrail.evaluate(samples: [sample(97)], manualPolicyActive: true).forceAuto)
        XCTAssertTrue(guardrail.isLatched)
        XCTAssertFalse(guardrail.evaluate(samples: [sample(95)], manualPolicyActive: true).forceAuto)
        XCTAssertFalse(guardrail.isLatched)
    }

    func testHotspotLatchUsesHotspotReleaseThreshold() {
        var guardrail = FanSafetyGuard()  // Tp* effective ceiling 110, release at 105
        _ = guardrail.evaluate(samples: [sample(110, sensor: "Tp3P")], manualPolicyActive: true)
        _ = guardrail.evaluate(samples: [sample(110, sensor: "Tp3P")], manualPolicyActive: true)
        XCTAssertTrue(guardrail.isLatched)
        XCTAssertTrue(guardrail.evaluate(samples: [sample(106, sensor: "Tp3P")], manualPolicyActive: true).forceAuto)
        XCTAssertTrue(guardrail.isLatched)
        XCTAssertFalse(guardrail.evaluate(samples: [sample(105, sensor: "Tp3P")], manualPolicyActive: true).forceAuto)
        XCTAssertFalse(guardrail.isLatched)
    }

    func testLatchReleasesWhileSystemInControl() {
        var guardrail = FanSafetyGuard()
        _ = guardrail.evaluate(samples: [sample(101)], manualPolicyActive: true)
        _ = guardrail.evaluate(samples: [sample(101)], manualPolicyActive: true)
        XCTAssertTrue(guardrail.isLatched)
        _ = guardrail.evaluate(samples: [sample(94)], manualPolicyActive: false)
        XCTAssertFalse(guardrail.isLatched)
        XCTAssertFalse(guardrail.evaluate(samples: [sample(101)], manualPolicyActive: true).forceAuto)
        XCTAssertFalse(guardrail.isLatched)
    }

    func testStartupReconciliationRestoresCrashResidueOnlyWithoutLocalPolicy() {
        let reconciler = FanStartupReconciler()
        XCTAssertTrue(reconciler.shouldRestoreAuto(hasLocalManualPolicy: false, fanModes: [0: 1], ftstValue: 0))
        XCTAssertTrue(reconciler.shouldRestoreAuto(hasLocalManualPolicy: false, fanModes: [0: 0], ftstValue: 1))
        XCTAssertFalse(reconciler.shouldRestoreAuto(hasLocalManualPolicy: true, fanModes: [0: 1], ftstValue: 1))
        XCTAssertFalse(reconciler.shouldRestoreAuto(hasLocalManualPolicy: false, fanModes: [0: 0, 1: 3], ftstValue: 0))
    }

    private func sample(_ celsius: Double, sensor: String = "cpu") -> FanTemperatureSample {
        FanTemperatureSample(sensor: sensor, celsius: celsius)
    }
}
