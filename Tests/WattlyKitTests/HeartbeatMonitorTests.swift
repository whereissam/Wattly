import XCTest
@testable import WattlyKit

final class HeartbeatMonitorTests: XCTestCase {
    func testResetsWhenAppGoesSilentWhileAwake() {
        var m = HeartbeatMonitor(uptime: 0, wall: 1000)
        XCTAssertFalse(m.shouldReset(uptime: 15, wall: 1015))
        XCTAssertFalse(m.shouldReset(uptime: 30, wall: 1030))
        XCTAssertTrue(m.shouldReset(uptime: 45, wall: 1045))
    }

    func testHeartbeatsKeepItAlive() {
        var m = HeartbeatMonitor(uptime: 0, wall: 1000)
        for t in stride(from: 15.0, through: 300, by: 15) {
            m.heartbeat(uptime: t - 5)
            XCTAssertFalse(m.shouldReset(uptime: t, wall: 1000 + t))
        }
    }

    /// The overnight bug: 30 min asleep, then a 45 s dark wake with the app
    /// still suspended. Must not reset.
    func testSleepThenDarkWakeDoesNotReset() {
        var m = HeartbeatMonitor(uptime: 0, wall: 1000)
        m.heartbeat(uptime: 10)
        XCTAssertFalse(m.shouldReset(uptime: 15, wall: 1015))
        // Asleep: uptime barely moves, wall clock jumps 30 minutes.
        XCTAssertFalse(m.shouldReset(uptime: 16, wall: 1015 + 1800))
        XCTAssertFalse(m.shouldReset(uptime: 31, wall: 1015 + 1815))
        XCTAssertFalse(m.shouldReset(uptime: 46, wall: 1015 + 1830))
        XCTAssertFalse(m.shouldReset(uptime: 61, wall: 1015 + 1845))
    }

    func testResetsIfAppStaysSilentPastGraceAfterWake() {
        var m = HeartbeatMonitor(uptime: 0, wall: 1000)
        XCTAssertFalse(m.shouldReset(uptime: 1, wall: 3000)) // woke from sleep
        var t = 1.0
        while t + 15 < 121 { t += 15; XCTAssertFalse(m.shouldReset(uptime: t, wall: 3000 + t - 1)) }
        t += 15
        XCTAssertTrue(m.shouldReset(uptime: t, wall: 3000 + t - 1))
    }

    func testAppResumingAfterWakeKeepsControl() {
        var m = HeartbeatMonitor(uptime: 0, wall: 1000)
        XCTAssertFalse(m.shouldReset(uptime: 1, wall: 5000))
        m.heartbeat(uptime: 20)
        for t in stride(from: 16.0, through: 400, by: 15) {
            if Int(t) % 30 == 1 { m.heartbeat(uptime: t) }
            XCTAssertFalse(m.shouldReset(uptime: t, wall: 5000 + t))
        }
    }
}
