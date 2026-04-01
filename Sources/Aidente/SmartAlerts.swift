import Foundation
import BatteryKit
import AidenteKit

/// Rate-limited contextual battery alerts. Each alert type fires at most once per 24 hours.
final class SmartAlerts: @unchecked Sendable {

    static let shared = SmartAlerts()

    private let lock = NSLock()
    private let defaults = UserDefaults.standard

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

    // MARK: - Private

    /// Fire the alert if 24 hours have passed since last fire for this key.
    private func fireIfReady(key: String, alert: () -> Void) {
        let lastFired = defaults.object(forKey: key) as? Date ?? .distantPast
        guard Date().timeIntervalSince(lastFired) > 86400 else { return }
        defaults.set(Date(), forKey: key)
        alert()
    }
}
