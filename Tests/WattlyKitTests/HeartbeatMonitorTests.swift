import XCTest
@testable import WattlyKit

final class HeartbeatMonitorTests: XCTestCase {
    private func connected(at uptime: TimeInterval = 0, wall: TimeInterval = 1000) -> HeartbeatMonitor {
        var m = HeartbeatMonitor(uptime: uptime, wall: wall)
        m.heartbeat(uptime: uptime)
        return m
    }

    func testAppGoingSilentOnlyReleasesDischarge() {
        var m = connected()
        XCTAssertEqual(m.check(uptime: 15, wall: 1015), .none)
        XCTAssertEqual(m.check(uptime: 30, wall: 1030), .none)
        XCTAssertEqual(m.check(uptime: 45, wall: 1045), .releaseDischarge)
        // Once, not on every check.
        XCTAssertEqual(m.check(uptime: 60, wall: 1060), .none)
    }

    func testHeartbeatsKeepItQuiet() {
        var m = connected()
        for t in stride(from: 15.0, through: 300, by: 15) {
            m.heartbeat(uptime: t - 5)
            XCTAssertEqual(m.check(uptime: t, wall: 1000 + t), .none)
        }
    }

    /// The overnight bug: 30 min asleep, then a dark wake with the app still
    /// suspended. Nothing may happen.
    func testSleepThenDarkWakeDoesNothing() {
        var m = connected()
        m.heartbeat(uptime: 10)
        XCTAssertEqual(m.check(uptime: 15, wall: 1015), .none)
        XCTAssertEqual(m.check(uptime: 16, wall: 1015 + 1800), .none)
        for t in stride(from: 31.0, through: 121, by: 15) {
            XCTAssertEqual(m.check(uptime: t, wall: 1015 + 1785 + t), .none)
        }
    }

    func testSilentPastGraceAfterWakeReleasesDischarge() {
        var m = connected()
        XCTAssertEqual(m.check(uptime: 1, wall: 3000), .none) // woke from sleep
        var t = 1.0
        while t + 15 < 121 { t += 15; XCTAssertEqual(m.check(uptime: t, wall: 2999 + t), .none) }
        t += 15
        XCTAssertEqual(m.check(uptime: t, wall: 2999 + t), .releaseDischarge)
    }

    func testAbandonedAppRestoresChargingAfterADayAwake() {
        var m = connected()
        XCTAssertEqual(m.check(uptime: 45, wall: 1045), .releaseDischarge)
        XCTAssertEqual(m.check(uptime: 45 + 23 * 3600, wall: 1045 + 23 * 3600), .none)
        XCTAssertEqual(m.check(uptime: 46 + 24 * 3600, wall: 1046 + 24 * 3600), .fullReset)
        XCTAssertEqual(m.check(uptime: 60 + 24 * 3600, wall: 1060 + 24 * 3600), .none)
    }

    func testAppNeverConnectingRestoresChargingAfterADayAwake() {
        var m = HeartbeatMonitor(uptime: 0, wall: 1000)
        XCTAssertEqual(m.check(uptime: 45, wall: 1045), .none)
        XCTAssertEqual(m.check(uptime: 1 + 24 * 3600, wall: 1001 + 24 * 3600), .fullReset)
    }

    func testAppReturningClearsTheCountdown() {
        var m = connected()
        XCTAssertEqual(m.check(uptime: 45, wall: 1045), .releaseDischarge)
        m.heartbeat(uptime: 20 * 3600)
        XCTAssertEqual(m.check(uptime: 25 * 3600, wall: 1000 + 25 * 3600), .releaseDischarge)
        XCTAssertEqual(m.check(uptime: 48 * 3600, wall: 1000 + 48 * 3600), .none)
    }
}
