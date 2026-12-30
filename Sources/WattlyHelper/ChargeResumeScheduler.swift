import Foundation
import IOKit.pwr_mgt
import WattlyKit
import BatteryKit

/// Lets charging resume at a set time even while the Mac sleeps.
///
/// The app holds charging off at the limit with the SMC, and that state stays
/// in place while the Mac sleeps. For a top-up that must finish before the
/// usual unplug time (learned top-up, "by morning"), the app asks for a
/// resume time: the helper schedules a wake then (scheduling a wake needs
/// root) and, when the time comes, clears the inhibit and forced-discharge
/// keys so the battery charges. The app takes over again when it next runs.
///
/// Deliberately narrow: it can only *allow* charging, at most 24 h ahead,
/// and one request replaces the last.
final class ChargeResumeScheduler: @unchecked Sendable {
    static let shared = ChargeResumeScheduler()

    static let maximumLead: TimeInterval = 24 * 3600
    private static let wakeID = "\(BundleIDs.helper).charge-resume"

    private let queue = DispatchQueue(label: "\(BundleIDs.helper).charge-resume")
    private var timer: DispatchSourceTimer?
    private var scheduledWake: Date?
    private let hardware = HardwareDetector().detect()

    /// Schedule (or with nil, cancel) the resume. Throws on a time out of range.
    func schedule(at date: Date?) throws {
        if let date {
            let lead = date.timeIntervalSinceNow
            guard lead > 0, lead <= Self.maximumLead else {
                throw helperError(.invalidArgument, "Resume time must be within the next 24 hours")
            }
        }
        queue.sync {
            cancelLocked()
            guard let date else {
                AuditLog.shared.log(action: "scheduleChargeResume", result: "cancelled")
                return
            }
            let wakeResult = IOPMSchedulePowerEvent(date as CFDate, Self.wakeID as CFString, kIOPMAutoWake as CFString)
            if wakeResult == kIOReturnSuccess { scheduledWake = date }

            let t = DispatchSource.makeTimerSource(queue: queue)
            // Wall time, so the timer counts the time spent asleep.
            t.schedule(wallDeadline: .now() + date.timeIntervalSinceNow, leeway: .seconds(5))
            t.setEventHandler { [weak self] in self?.fire() }
            t.resume()
            timer = t
            AuditLog.shared.log(action: "scheduleChargeResume",
                                key: ISO8601DateFormatter().string(from: date),
                                result: wakeResult == kIOReturnSuccess ? "ok" : "timer only (wake \(wakeResult))")
        }
    }

    private func cancelLocked() {
        timer?.cancel()
        timer = nil
        if let wake = scheduledWake {
            IOPMCancelScheduledPowerEvent(wake as CFDate, Self.wakeID as CFString, kIOPMAutoWake as CFString)
            scheduledWake = nil
        }
    }

    private func fire() {
        timer?.cancel()
        timer = nil
        scheduledWake = nil
        guard let smc = try? SMCClient() else {
            AuditLog.shared.log(action: "chargeResume", result: "error: SMC unavailable")
            return
        }
        let keys = hardware.smcKeys
        var cleared: [String] = []
        for key in [keys.inhibitChargingKey ?? keys.inhibitChargingFallbackKey, keys.forceDischargeKey].compactMap({ $0 }) {
            if (try? smc.writeKey(key, bytes: [0x00])) != nil { cleared.append(key) }
        }
        AuditLog.shared.log(action: "chargeResume", key: cleared.joined(separator: ","),
                            result: cleared.isEmpty ? "error: no keys written" : "ok")
    }
}
