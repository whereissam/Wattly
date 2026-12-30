import XCTest
@testable import WattlyPhone

final class ChargeRateEstimatorTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 0)
    private func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    /// Simulates the app reading every `every` minutes from `from` to `to`, with the level rising `perMinute`.
    private func watch(_ e: inout ChargeRateEstimator, from: Double, to: Double, every: Double = 0.1,
                       startLevel: Double, perMinute: Double, step: Int = 1) {
        var m = from
        while m <= to {
            let raw = startLevel + (m - from) * perMinute
            e.record(level: Int(raw) / step * step, at: at(m), charging: true)
            m += every
        }
    }

    func testPreciseRateFromWatchedSteps() {
        var e = ChargeRateEstimator()
        watch(&e, from: 0, to: 10, startLevel: 40.5, perMinute: 1)
        let r = e.rate()!
        XCTAssertEqual(r.quality, .precise)
        XCTAssertEqual(r.percentPerMinute, 1, accuracy: 0.05)
    }

    /// The reported bug: 5 % steps on a slow charger never produced a number.
    func testFivePercentStepsOnSlowCharger() {
        var e = ChargeRateEstimator()
        // 0.3 %/min → a 5 % step every ~17 min, longer than the old 15-minute window.
        watch(&e, from: 0, to: 40, every: 0.5, startLevel: 41, perMinute: 0.3, step: 5)
        let r = e.rate()!
        XCTAssertEqual(r.quality, .precise)
        XCTAssertEqual(r.percentPerMinute, 0.3, accuracy: 0.03)
        XCTAssertEqual(e.stepSize, 5)
    }

    /// App in the background while charging: only a rough average is possible.
    func testAverageAfterBackgroundGap() throws {
        var e = ChargeRateEstimator()
        e.record(level: 50, at: at(0), charging: true)
        XCTAssertNil(e.rate())
        e.record(level: 60, at: at(20), charging: true) // came back 20 min later, +10 %
        let r = try XCTUnwrap(e.rate())
        XCTAssertEqual(r.quality, .average)
        XCTAssertEqual(r.percentPerMinute, 0.5, accuracy: 1e-9)
        XCTAssertTrue(e.boundaries.isEmpty, "a change seen after a gap has no known time")
    }

    func testStateSurvivesEncoding() throws {
        var e = ChargeRateEstimator()
        e.record(level: 50, at: at(0), charging: true)
        e.record(level: 60, at: at(20), charging: true)
        let copy = try JSONDecoder().decode(ChargeRateEstimator.self, from: JSONEncoder().encode(e))
        XCTAssertEqual(copy, e)
    }

    func testTooShortForAverage() {
        var e = ChargeRateEstimator()
        e.record(level: 50, at: at(0), charging: true)
        e.record(level: 51, at: at(2.5), charging: true) // after a gap, so not a boundary
        XCTAssertNil(e.rate())
    }

    func testOverdueStepSlowsTheEstimate() {
        var e = ChargeRateEstimator()
        watch(&e, from: 0, to: 3.95, startLevel: 30.5, perMinute: 1)
        let fast = e.rate()!.percentPerMinute
        // Watched for 10 more minutes without a change.
        var m = 4.0
        while m < 14 { e.record(level: 34, at: at(m), charging: true); m += 0.5 }
        XCTAssertLessThan(e.rate()!.percentPerMinute, fast / 2)
    }

    func testUnplugOrDropResets() {
        var e = ChargeRateEstimator()
        e.record(level: 40, at: at(0), charging: true)
        e.record(level: 41, at: at(1), charging: true)
        e.record(level: 41, at: at(2), charging: false)
        XCTAssertNil(e.start)
        e.record(level: 60, at: at(3), charging: true)
        e.record(level: 55, at: at(4), charging: true)
        XCTAssertEqual(e.start?.level, 55)
    }

    func testWattsAndMinutes() {
        var e = ChargeRateEstimator()
        e.record(level: 50, at: at(0), charging: true)
        e.record(level: 60, at: at(10), charging: true) // 1 %/min average
        XCTAssertEqual(e.watts(capacityWh: 13.475)!, 8.085, accuracy: 0.01)
        XCTAssertEqual(e.minutes(from: 60, to: 80)!, 20, accuracy: 1e-9)
    }
}

final class ReadableDevicesTests: XCTestCase {
    func testDropsBusesAndRepeats() {
        XCTAssertEqual(PortCard.readableDevices(["Apple Inc.", "USB31Bus", "iPhone", "Apple Inc.", " ", "USB3.1 Root Hub"]),
                       ["Apple Inc.", "iPhone"])
    }
}
