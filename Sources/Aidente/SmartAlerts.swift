import Foundation
import BatteryKit
import AidenteKit

/// Rate-limited contextual battery alerts. Each alert type fires at most once per 24 hours.
final class SmartAlerts: @unchecked Sendable {

    static let shared = SmartAlerts()

    private let lock = NSLock()
    private let defaults = UserDefaults.standard

    /// Tracks when "AC connected but not charging while below limit" first started,
    /// so we can fire the alert only after the condition is sustained.
    private var stallStartedAt: Date?

    /// Whether the launch-time overcharge check has run yet this session.
    private var launchOverchargeChecked: Bool = false

    /// Minimum time the charging-stall condition must persist before alerting.
    private let stallAlertThreshold: TimeInterval = 90

    private init() {}

    /// Evaluate battery status and fire applicable alerts.
    func evaluate(status: BatteryStatus) {
        lock.lock()
        defer { lock.unlock() }

        // High cycle count
        if status.cycleCount > 900 {
            fireIfReady(key: "smartAlert.highCycles") {
                NotificationManager.shared.postSmartAlert(
                    title: "High Cycle Count",
                    body: "Your battery has \(status.cycleCount) cycles. Consider monitoring health closely."
                )
            }
        }

        // Low health
        if status.healthPercent < 80 {
            fireIfReady(key: "smartAlert.lowHealth") {
                NotificationManager.shared.postSmartAlert(
                    title: "Battery Health Below 80%",
                    body: String(format: "Battery health is %.1f%%. Consider a service appointment.", status.healthPercent)
                )
            }
        }

        // High temperature while not charging
        if status.temperature > 40 && !status.isCharging {
            fireIfReady(key: "smartAlert.highTemp") {
                NotificationManager.shared.postSmartAlert(
                    title: "Battery Temperature High",
                    body: String(format: "Battery temperature is %.1f\u{00B0}C. Consider improving airflow.", status.temperature)
                )
            }
        }

        // Rapid degradation check
        if let delta = BatteryHistory.shared.healthDelta(days: 90), delta < -2 {
            fireIfReady(key: "smartAlert.rapidDegradation") {
                NotificationManager.shared.postSmartAlert(
                    title: "Rapid Health Decline",
                    body: String(format: "Battery health dropped %.1f%% in the last 90 days.", abs(delta))
                )
            }
        }

        // Stress score suggestion (max 1/day)
        let stress = StressScoreEngine.shared.todayScore()
        if stress.score > 30, let suggestion = stress.suggestion {
            fireIfReady(key: "smartAlert.stressSuggestion") {
                NotificationManager.shared.postSmartAlert(
                    title: "Battery Stress: \(stress.level.displayName)",
                    body: suggestion
                )
            }
        }
    }

    /// Detect a sustained "AC connected, below limit, but not charging" condition —
    /// usually caused by an under-powered USB-C hub or external monitor.
    ///
    /// Call from the power-source monitor handler on every event.
    func evaluateChargingStall(
        status: BatteryStatus,
        controlState: ChargeControlState?,
        chargeLimitPercent: Int,
        chargeOverrideActive: Bool
    ) {
        lock.lock()
        defer { lock.unlock() }

        // We expect to be charging if: AC is connected, below the limit, and nothing
        // in the app or system is telling charging to stop.
        let shouldBeCharging =
            status.isACConnected &&
            !status.isCharging &&
            status.currentPercent < (chargeLimitPercent - 2) &&
            controlState?.isInhibiting != true &&
            controlState?.isHeatProtectionActive != true &&
            controlState?.isDischarging != true &&
            !chargeOverrideActive

        guard shouldBeCharging else {
            stallStartedAt = nil
            return
        }

        if let started = stallStartedAt {
            if Date().timeIntervalSince(started) >= stallAlertThreshold {
                fireIfReady(key: "smartAlert.externalAdapter") {
                    NotificationManager.shared.postExternalAdapterChargingError(
                        adapterWatts: status.adapterWatts
                    )
                }
                stallStartedAt = nil
            }
        } else {
            stallStartedAt = Date()
        }
    }

    /// Check once at app launch whether the battery is above the configured limit —
    /// indicates Aidente or the helper was not running while charging continued.
    ///
    /// Call once after the view model has loaded its persisted override/schedule state.
    func checkLaunchOvercharge(
        status: BatteryStatus,
        chargeLimitPercent: Int,
        chargeOverrideActive: Bool,
        scheduleTargetsFull: Bool
    ) {
        lock.lock()
        defer { lock.unlock() }

        guard !launchOverchargeChecked else { return }
        launchOverchargeChecked = true

        // Don't alert if a top-up/override or schedule legitimately pushed past the limit.
        guard !chargeOverrideActive, !scheduleTargetsFull else { return }

        // Require a meaningful margin to avoid noise from a 1–2% reporting drift.
        guard status.currentPercent > chargeLimitPercent + 5 else { return }

        // Skip when the limit isn't meaningfully below full anyway.
        guard chargeLimitPercent < 95 else { return }

        NotificationManager.shared.postOverchargedOnLaunch(
            percent: status.currentPercent,
            limit: chargeLimitPercent
        )
    }

    // MARK: - Private

    /// Fire the alert if 24 hours have passed since last fire for this key.
    private func fireIfReady(key: String, alert: () -> Void) {
        let lastFired = defaults.object(forKey: key) as? Date ?? .distantPast
        guard Date().timeIntervalSince(lastFired) > 86400 else { return }
        defaults.set(Date(), forKey: key)
        alert()
    }
}
