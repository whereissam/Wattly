import Foundation

/// Decides when the helper's watchdog should give up on the app.
///
/// Time is measured on the uptime clock, which stops while the Mac sleeps.
/// The app cannot send heartbeats while asleep, so the old wall-clock check
/// fired on the first dark wake and turned charging back on overnight. A
/// sleep is spotted by the wall clock running ahead of uptime between two
/// checks; after one, the app gets a grace period to resume.
public struct HeartbeatMonitor: Sendable {
    public let timeout: TimeInterval
    public let graceAfterSleep: TimeInterval
    /// Wall time running this far ahead of uptime between checks means a sleep.
    public let sleepThreshold: TimeInterval

    private var lastBeatUptime: TimeInterval
    private var lastCheckUptime: TimeInterval
    private var lastCheckWall: TimeInterval
    private var graceUntilUptime: TimeInterval = 0

    public init(uptime: TimeInterval, wall: TimeInterval,
                timeout: TimeInterval = 30, graceAfterSleep: TimeInterval = 120, sleepThreshold: TimeInterval = 5) {
        self.timeout = timeout
        self.graceAfterSleep = graceAfterSleep
        self.sleepThreshold = sleepThreshold
        lastBeatUptime = uptime
        lastCheckUptime = uptime
        lastCheckWall = wall
    }

    public mutating func heartbeat(uptime: TimeInterval) {
        lastBeatUptime = uptime
    }

    /// True when the app has been silent too long while the Mac was awake.
    public mutating func shouldReset(uptime: TimeInterval, wall: TimeInterval) -> Bool {
        let slept = (wall - lastCheckWall) - (uptime - lastCheckUptime) > sleepThreshold
        lastCheckUptime = uptime
        lastCheckWall = wall
        if slept {
            graceUntilUptime = uptime + graceAfterSleep
            return false
        }
        if uptime < graceUntilUptime { return false }
        return uptime - lastBeatUptime > timeout
    }
}
