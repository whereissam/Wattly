import XCTest
@testable import WattlyKit

final class ChargeSessionTrackerTests: XCTestCase {

    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    func testCompletedSessionAggregates() {
        let tracker = ChargeSessionTracker()
        // Charging from 50% to 80% over 30 minutes, two power samples.
        XCTAssertNil(tracker.record(isCharging: true, percent: 50, watts: 20, temp: 30, date: base))
        XCTAssertTrue(tracker.isTracking)
        XCTAssertNil(tracker.record(isCharging: true, percent: 65, watts: 30, temp: 34, date: base + 900))
        XCTAssertNil(tracker.record(isCharging: true, percent: 80, watts: 10, temp: 32, date: base + 1800))

        // Charging stops → session finalizes.
        let session = tracker.record(isCharging: false, percent: 80, watts: 0, temp: 31, date: base + 1860)
        let s = try! XCTUnwrap(session)
        XCTAssertEqual(s.startPercent, 50)
        XCTAssertEqual(s.endPercent, 80)
        XCTAssertEqual(s.percentGained, 30)
        XCTAssertEqual(s.duration, 1860, accuracy: 1)   // start → stop-detection time
        XCTAssertEqual(s.avgWatts, 20, accuracy: 0.01)  // (20+30+10)/3
        XCTAssertEqual(s.minTemp, 30, accuracy: 0.01)
        XCTAssertEqual(s.maxTemp, 34, accuracy: 0.01)
        XCTAssertFalse(tracker.isTracking)
    }

    func testShortBlipIsDiscarded() {
        let tracker = ChargeSessionTracker()
        tracker.record(isCharging: true, percent: 79, watts: 5, temp: 30, date: base)
        // Stops after only 10s and no percent gain — below thresholds.
        let session = tracker.record(isCharging: false, percent: 79, watts: 0, temp: 30, date: base + 10)
        XCTAssertNil(session)
    }

    func testNoGainIsDiscarded() {
        let tracker = ChargeSessionTracker()
        tracker.record(isCharging: true, percent: 80, watts: 5, temp: 30, date: base)
        // Long duration but battery never gained a percent (holding at limit).
        let session = tracker.record(isCharging: false, percent: 80, watts: 0, temp: 30, date: base + 3600)
        XCTAssertNil(session)
    }

    func testWhileNotChargingReturnsNil() {
        let tracker = ChargeSessionTracker()
        XCTAssertNil(tracker.record(isCharging: false, percent: 50, watts: 0, temp: 30, date: base))
        XCTAssertFalse(tracker.isTracking)
    }

    func testMissingTemperatureYieldsZeroRange() {
        let tracker = ChargeSessionTracker()
        tracker.record(isCharging: true, percent: 40, watts: 25, temp: 0, date: base)
        tracker.record(isCharging: true, percent: 70, watts: 25, temp: 0, date: base + 1200)
        let s = try! XCTUnwrap(tracker.record(isCharging: false, percent: 70, watts: 0, temp: 0, date: base + 1260))
        XCTAssertEqual(s.minTemp, 0)
        XCTAssertEqual(s.maxTemp, 0)
        XCTAssertEqual(s.avgWatts, 25, accuracy: 0.01)
    }

    func testFinalizeAtClosesInProgressSession() {
        let tracker = ChargeSessionTracker()
        tracker.record(isCharging: true, percent: 30, watts: 40, temp: 33, date: base)
        tracker.record(isCharging: true, percent: 55, watts: 40, temp: 33, date: base + 600)
        // Simulate AC disconnect mid-charge.
        let s = try! XCTUnwrap(tracker.finalize(at: base + 660))
        XCTAssertEqual(s.endPercent, 55)
        XCTAssertFalse(tracker.isTracking)
    }
}
