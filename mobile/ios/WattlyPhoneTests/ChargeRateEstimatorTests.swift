import XCTest
@testable import WattlyPhone

final class ChargeRateEstimatorTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 0)
    private func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }

    func testNeedsTwoRealStepsBeforeEstimating() {
        var e = ChargeRateEstimator()
        e.record(level: 40, at: at(0), charging: true)
        e.record(level: 41, at: at(20), charging: true)
        XCTAssertNil(e.percentPerMinute(now: at(25)))
        e.record(level: 42, at: at(50), charging: true)
        XCTAssertEqual(e.percentPerMinute(now: at(55))!, 2, accuracy: 1e-9) // 1 % in 30 s
    }

    func testWattsFromBatterySize() {
        var e = ChargeRateEstimator()
        for (i, s) in [0.0, 10, 70, 130].enumerated() { e.record(level: 30 + i, at: at(s), charging: true) }
        // 1 %/min on a 13.48 Wh battery (3500 mAh × 3.85 V) ≈ 8.09 W
        XCTAssertEqual(e.watts(capacityWh: 13.475, now: at(130))!, 8.085, accuracy: 0.01)
    }

    func testOverdueStepSlowsTheEstimate() {
        var e = ChargeRateEstimator()
        for (i, s) in [0.0, 10, 70, 130].enumerated() { e.record(level: 30 + i, at: at(s), charging: true) }
        XCTAssertLessThan(e.percentPerMinute(now: at(400))!, 0.5)
    }

    func testUnplugResets() {
        var e = ChargeRateEstimator()
        e.record(level: 40, at: at(0), charging: true)
        e.record(level: 41, at: at(10), charging: true)
        e.record(level: 41, at: at(20), charging: false)
        XCTAssertTrue(e.steps.isEmpty)
    }

    func testMinutesToTarget() {
        var e = ChargeRateEstimator()
        for (i, s) in [0.0, 10, 70, 130].enumerated() { e.record(level: 30 + i, at: at(s), charging: true) }
        XCTAssertEqual(e.minutes(from: 33, to: 80, now: at(130))!, 47, accuracy: 1e-9)
    }
}

final class ReadableDevicesTests: XCTestCase {
    func testDropsBusesAndRepeats() {
        XCTAssertEqual(PortCard.readableDevices(["Apple Inc.", "USB31Bus", "iPhone", "Apple Inc.", " ", "USB3.1 Root Hub"]),
                       ["Apple Inc.", "iPhone"])
    }
}
