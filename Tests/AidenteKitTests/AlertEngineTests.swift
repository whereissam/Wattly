import XCTest
@testable import AidenteKit

final class AlertEngineTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 0)

    private func cpuRule(for seconds: Double = 10, cooldown: Double = 300, resolve: Bool = false) -> AlertRule {
        AlertRule(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!,
            name: "CPU",
            metric: .cpuThrottle,
            threshold: 80,
            forSeconds: seconds,
            cooldownSeconds: cooldown,
            resolve: resolve
        )
    }

    func testDebounceDelaysFiringUntilHeldLongEnough() {
        var engine = AlertEngine()
        let rule = cpuRule(for: 10)
        let throttled = AlertConditionInput(cpuSpeedLimitPercent: 60)

        XCTAssertTrue(engine.evaluate(rules: [rule], input: throttled, now: t0).isEmpty)
        XCTAssertTrue(engine.evaluate(rules: [rule], input: throttled, now: t0.addingTimeInterval(5)).isEmpty)
        let fired = engine.evaluate(rules: [rule], input: throttled, now: t0.addingTimeInterval(10))
        XCTAssertEqual(fired.count, 1)
        XCTAssertEqual(fired.first?.kind, .fired)
        XCTAssertEqual(fired.first?.value, 60)
    }

    func testCooldownSuppressesRefiring() {
        var engine = AlertEngine()
        let rule = cpuRule(for: 0, cooldown: 300)
        let throttled = AlertConditionInput(cpuSpeedLimitPercent: 50)

        XCTAssertEqual(engine.evaluate(rules: [rule], input: throttled, now: t0).count, 1)
        // Still active but within cooldown → no new event.
        XCTAssertTrue(engine.evaluate(rules: [rule], input: throttled, now: t0.addingTimeInterval(100)).isEmpty)
        // Cooldown elapsed → fires again.
        XCTAssertEqual(engine.evaluate(rules: [rule], input: throttled, now: t0.addingTimeInterval(300)).count, 1)
    }

    func testResolveEmitsWhenConditionClears() {
        var engine = AlertEngine()
        let rule = cpuRule(for: 0, cooldown: 300, resolve: true)
        let throttled = AlertConditionInput(cpuSpeedLimitPercent: 50)
        let healthy = AlertConditionInput(cpuSpeedLimitPercent: 100)

        XCTAssertEqual(engine.evaluate(rules: [rule], input: throttled, now: t0).first?.kind, .fired)
        let resolved = engine.evaluate(rules: [rule], input: healthy, now: t0.addingTimeInterval(10))
        XCTAssertEqual(resolved.first?.kind, .resolved)
    }

    func testNoResolveWhenRuleDoesNotRequestIt() {
        var engine = AlertEngine()
        let rule = cpuRule(for: 0, resolve: false)
        _ = engine.evaluate(rules: [rule], input: AlertConditionInput(cpuSpeedLimitPercent: 50), now: t0)
        let cleared = engine.evaluate(rules: [rule], input: AlertConditionInput(cpuSpeedLimitPercent: 100), now: t0.addingTimeInterval(5))
        XCTAssertTrue(cleared.isEmpty)
    }

    func testThermalPressureFiresAtOrAboveSeverity() {
        var engine = AlertEngine()
        let rule = AlertRule(name: "TP", metric: .thermalPressure, threshold: 2, forSeconds: 0)
        XCTAssertTrue(engine.evaluate(rules: [rule], input: AlertConditionInput(thermalPressureSeverity: 1), now: t0).isEmpty)
        XCTAssertEqual(engine.evaluate(rules: [rule], input: AlertConditionInput(thermalPressureSeverity: 2), now: t0.addingTimeInterval(1)).count, 1)
    }

    func testBatteryTemperatureFiresAboveThreshold() {
        var engine = AlertEngine()
        let rule = AlertRule(name: "Hot", metric: .batteryTemperature, threshold: 40, forSeconds: 0)
        XCTAssertTrue(engine.evaluate(rules: [rule], input: AlertConditionInput(batteryTemperatureC: 39), now: t0).isEmpty)
        XCTAssertEqual(engine.evaluate(rules: [rule], input: AlertConditionInput(batteryTemperatureC: 41), now: t0.addingTimeInterval(1)).count, 1)
    }

    func testDisabledRuleNeverFires() {
        var engine = AlertEngine()
        var rule = cpuRule(for: 0)
        rule.enabled = false
        XCTAssertTrue(engine.evaluate(rules: [rule], input: AlertConditionInput(cpuSpeedLimitPercent: 10), now: t0).isEmpty)
    }

    func testMissingMetricDataDoesNotFire() {
        var engine = AlertEngine()
        let rule = cpuRule(for: 0)
        XCTAssertTrue(engine.evaluate(rules: [rule], input: AlertConditionInput(cpuSpeedLimitPercent: nil), now: t0).isEmpty)
    }

    func testSeverityMapping() {
        XCTAssertEqual(ThermalPressure.nominal.severity, 0)
        XCTAssertEqual(ThermalPressure.fair.severity, 1)
        XCTAssertEqual(ThermalPressure.serious.severity, 2)
        XCTAssertEqual(ThermalPressure.critical.severity, 3)
        XCTAssertEqual(ThermalPressure.unknown.severity, 0)
    }
}
