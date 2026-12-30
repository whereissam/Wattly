import Foundation
import WattlyKit

/// Watches the app's heartbeats. The charge limit stays set when the app goes
/// away: only a forced discharge is stopped, and normal
/// charging comes back only if the app stays gone for a day awake (see
/// HeartbeatMonitor).
final class Watchdog: @unchecked Sendable {
    static let shared = Watchdog()

    /// If no heartbeat received within this interval, reset to default.
    private let timeout: TimeInterval = 30.0

    private var timer: DispatchSourceTimer?
    /// Uptime-clock heartbeat check: time asleep doesn't count as silence.
    private var monitor = HeartbeatMonitor(uptime: Watchdog.uptime(), wall: Date().timeIntervalSince1970)
    private let queue = DispatchQueue(label: "\(BundleIDs.helper).watchdog")
    private var hasActiveClient = false

    private init() {}

    /// Start the watchdog timer. Called once when the helper starts.
    func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + timeout, repeating: timeout / 2)
        timer.setEventHandler { [weak self] in
            self?.check()
        }
        timer.resume()
        self.timer = timer
        AuditLog.shared.log(action: "watchdog_started",
                            key: "timeout=\(Int(timeout))s")
    }

    /// Record a heartbeat from the app.
    func receivedHeartbeat() {
        queue.async { [self] in
            monitor.heartbeat(uptime: Self.uptime())
            if !hasActiveClient {
                hasActiveClient = true
                AuditLog.shared.log(action: "watchdog_client_connected")
            }
        }
    }

    /// Check if the app is still alive.
    private func check() {
        switch monitor.check(uptime: Self.uptime(), wall: Date().timeIntervalSince1970) {
        case .none:
            break
        case .releaseDischarge:
            AuditLog.shared.log(action: "watchdog_triggered",
                                key: "timeout=\(Int(timeout))s awake",
                                result: "app gone: discharge stopped, limit kept")
            releaseDischarge()
            hasActiveClient = false
        case .fullReset:
            AuditLog.shared.log(action: "watchdog_abandoned",
                                key: "no app for 24h awake",
                                result: "resetting to default")
            resetToSafeState()
        }
    }

    /// Undo only what is unsafe to leave on without the app: a forced
    /// discharge (it would drain the battery flat on AC), the MagSafe LED
    /// override and manual fans. The charge limit / inhibit stays, so a
    /// helper restart, app crash or app update doesn't charge to 100%.
    func releaseDischarge() {
        guard let smc = try? SMCClient() else {
            AuditLog.shared.log(action: "release_discharge", result: "smc_open_failed")
            return
        }
        let keys = HardwareDetector().detect().smcKeys
        if let key = keys.forceDischargeKey {
            do {
                try smc.writeKey(key, bytes: [0x00])
                AuditLog.shared.log(action: "release_discharge", key: key, newValue: "0x00")
            } catch {
                AuditLog.shared.log(action: "release_discharge", key: key,
                                    result: "error: \(error.localizedDescription)")
            }
        }
        if let key = keys.magSafeLEDKey {
            try? smc.writeKey(key, bytes: [0x01])  // 0x01 = auto
        }
        FanLoopController.shared.emergencyRestoreToAuto()
    }

    /// Seconds since boot, not counting time asleep.
    static func uptime() -> TimeInterval {
        TimeInterval(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000
    }

    /// Reset all charging controls to default. Called when the app has been
    /// gone for a day awake. Uninstall and "Reset to default" use the
    /// helper's resetToDefault instead.
    func resetToSafeState() {
        AuditLog.shared.log(action: "safety_reset", result: "starting")

        guard let smc = try? SMCClient() else {
            AuditLog.shared.log(action: "safety_reset", result: "smc_open_failed")
            return
        }

        let detector = HardwareDetector()
        let hardware = detector.detect()
        let keys = hardware.smcKeys

        if let key = keys.chargeLimitKey {
            do {
                try smc.writeKey(key, bytes: [100])
                AuditLog.shared.log(action: "safety_reset", key: key, newValue: "100")
            } catch {
                AuditLog.shared.log(action: "safety_reset", key: key,
                                    result: "error: \(error.localizedDescription)")
            }
        }

        if let key = keys.inhibitChargingKey {
            do {
                try smc.writeKey(key, bytes: [0x00])
                AuditLog.shared.log(action: "safety_reset", key: key, newValue: "0x00")
            } catch {
                AuditLog.shared.log(action: "safety_reset", key: key,
                                    result: "error: \(error.localizedDescription)")
            }
        }

        if let key = keys.forceDischargeKey {
            do {
                try smc.writeKey(key, bytes: [0x00])
                AuditLog.shared.log(action: "safety_reset", key: key, newValue: "0x00")
            } catch {
                AuditLog.shared.log(action: "safety_reset", key: key,
                                    result: "error: \(error.localizedDescription)")
            }
        }

        if let key = keys.magSafeLEDKey {
            do {
                try smc.writeKey(key, bytes: [0x01])  // 0x01 = auto
                AuditLog.shared.log(action: "safety_reset", key: key, newValue: "0x01")
            } catch {
                AuditLog.shared.log(action: "safety_reset", key: key,
                                    result: "error: \(error.localizedDescription)")
            }
        }

        // Restore system fan control (never leave fans pinned under manual control).
        FanLoopController.shared.emergencyRestoreToAuto()

        AuditLog.shared.log(action: "safety_reset", result: "complete")
    }
}
