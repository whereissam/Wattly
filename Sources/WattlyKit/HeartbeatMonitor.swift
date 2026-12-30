import Foundation

/// Decides what the helper does when the app stops sending heartbeats.
///
/// The charge limit stays set while the app is gone: an app crash, an app
/// update, a helper restart or a night asleep must not let the Mac charge
/// to 100%. Only a forced discharge is undone
/// when the app goes quiet, since nothing else would stop it before the
/// battery runs flat. If the app never comes back (deleted without
/// uninstalling), the helper restores normal charging after a day awake.
///
/// Time is measured on the uptime clock, which stops while the Mac sleeps:
/// the app cannot send heartbeats while asleep. A sleep is spotted by the
/// wall clock running ahead of uptime between two checks; after one, the
/// app gets a grace period to resume.
public struct HeartbeatMonitor: Sendable {
    public enum Action: Equatable, Sendable {
        case none
        /// The app went quiet: stop any forced discharge, keep the limit.
        case releaseDischarge
        /// The app has been gone for `abandonAfter`: restore normal charging.
        case fullReset
    }

    public let timeout: TimeInterval
    public let graceAfterSleep: TimeInterval
    public let abandonAfter: TimeInterval
    /// Wall time running this far ahead of uptime between checks means a sleep.
    public let sleepThreshold: TimeInterval

    private var lastBeatUptime: TimeInterval
    private var lastCheckUptime: TimeInterval
    private var lastCheckWall: TimeInterval
    private var graceUntilUptime: TimeInterval = 0
    /// Uptime when the app was last judged gone; nil while it is connected.
    private var goneSinceUptime: TimeInterval?
    private var abandoned = false

    /// Starts with no app connected: the helper may launch before the app.
    public init(uptime: TimeInterval, wall: TimeInterval,
                timeout: TimeInterval = 30, graceAfterSleep: TimeInterval = 120,
                abandonAfter: TimeInterval = 24 * 3600, sleepThreshold: TimeInterval = 5) {
        self.timeout = timeout
        self.graceAfterSleep = graceAfterSleep
        self.abandonAfter = abandonAfter
        self.sleepThreshold = sleepThreshold
        lastBeatUptime = uptime
        lastCheckUptime = uptime
        lastCheckWall = wall
        goneSinceUptime = uptime
    }

    public mutating func heartbeat(uptime: TimeInterval) {
        lastBeatUptime = uptime
        goneSinceUptime = nil
        abandoned = false
    }

    public mutating func check(uptime: TimeInterval, wall: TimeInterval) -> Action {
        let slept = (wall - lastCheckWall) - (uptime - lastCheckUptime) > sleepThreshold
        lastCheckUptime = uptime
        lastCheckWall = wall

        if let goneSince = goneSinceUptime {
            guard !abandoned, uptime - goneSince > abandonAfter else { return .none }
            abandoned = true
            return .fullReset
        }

        if slept {
            graceUntilUptime = uptime + graceAfterSleep
            return .none
        }
        if uptime < graceUntilUptime { return .none }
        guard uptime - lastBeatUptime > timeout else { return .none }
        goneSinceUptime = uptime
        return .releaseDischarge
    }
}
