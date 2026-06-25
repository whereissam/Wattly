import Foundation
import UserNotifications
import WattlyKit

/// Thin wrapper around UNUserNotificationCenter for all app notifications.
final class NotificationManager: @unchecked Sendable {

    static let shared = NotificationManager()

    /// Lazily initialized — UNUserNotificationCenter.current() requires a valid app bundle.
    /// Returns nil when running outside a .app bundle (e.g. swift build debug binary).
    private lazy var center: UNUserNotificationCenter? = {
        guard Bundle.main.bundleIdentifier != nil else { return nil }
        return UNUserNotificationCenter.current()
    }()

    private init() {}

    /// Request notification authorization for alerts and sounds.
    func requestAuthorization() {
        center?.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Whether notifications are enabled in user preferences.
    private var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: "notificationsEnabled")
    }

    // MARK: - Charge Limit

    /// Fired once per charge session when the battery first reaches the limit
    /// and settles into the holding state.
    func postChargeCompletion(limitPercent: Int, reason: String? = nil) {
        guard isEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Charged to \(limitPercent)% and holding"
        content.body = reason ?? "Charging paused \u{2014} user limit reached."
        content.sound = .default
        post(id: "charge-completion", content: content)
    }

    // MARK: - Heat Protection

    func postHeatProtectionTriggered(temperature: Double) {
        guard isEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Heat Protection Active"
        content.body = String(format: "Charging paused \u{2014} battery temperature %.1f\u{00B0}C exceeds threshold.", temperature)
        content.sound = .default
        post(id: "heat-protection-triggered", content: content)
    }

    func postHeatProtectionCleared() {
        guard isEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Heat Protection Cleared"
        content.body = "Temperature returned to normal \u{2014} charging resumed."
        content.sound = .default
        post(id: "heat-protection-cleared", content: content)
    }

    // MARK: - Calibration

    func postCalibrationPhaseChange(phase: CalibrationController.Phase) {
        guard isEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Battery Calibration"
        switch phase {
        case .chargingToFull:
            content.body = "Phase 1: Charging to 100%."
        case .dischargingToFloor:
            content.body = "Phase 2: Discharging to 10%. Keep Mac plugged in and awake."
        case .rechargingToFull:
            content.body = "Phase 3: Recharging to 100%."
        case .complete:
            content.body = "Calibration complete! Battery gauge has been recalibrated."
        case .cancelled:
            content.body = "Calibration cancelled."
        case .idle:
            return
        }
        content.sound = .default
        post(id: "calibration-phase-\(phase.rawValue)", content: content)
    }

    func postCalibrationComplete() {
        guard isEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Calibration Complete"
        content.body = "Battery gauge has been recalibrated successfully."
        content.sound = .default
        post(id: "calibration-complete", content: content)
    }

    // MARK: - Control Confidence

    func postControlDegraded() {
        guard isEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Charge Control Override Detected"
        content.body = "macOS may be overriding charge control. Possible causes: Optimized Charging, thermal pressure, or another battery app. Check System Settings \u{2192} Battery."
        content.sound = .default
        post(id: "control-degraded", content: content)
    }

    func postControlRecovered() {
        guard isEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Charge Control Restored"
        content.body = "Write verification passed \u{2014} full control resumed."
        content.sound = .default
        post(id: "control-recovered", content: content)
    }

    // MARK: - Calibration Abort

    func postCalibrationAborted(reason: String) {
        guard isEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Calibration Aborted"
        content.body = reason
        content.sound = .default
        post(id: "calibration-aborted", content: content)
    }

    // MARK: - Smart Alerts

    func postSmartAlert(title: String, body: String) {
        guard isEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        post(id: "smart-alert-\(title.hashValue)", content: content)
    }

    // MARK: - Health Report

    /// Periodic weekly/monthly battery health digest.
    func postHealthReport(title: String, body: String) {
        guard isEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        post(id: "health-report", content: content)
    }

    // MARK: - External Adapter / Charging Stall

    /// Fired when AC is connected but charging hasn't started after a sustained period —
    /// typical of an under-powered USB-C hub or external monitor that can't deliver charge.
    func postExternalAdapterChargingError(adapterWatts: Double?) {
        guard isEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Adapter Can't Charge"
        if let watts = adapterWatts, watts > 0 {
            content.body = String(format: "Connected to a %.0fW source but charging hasn't started. Some monitors and hubs can't deliver enough power. Try a different adapter.", watts)
        } else {
            content.body = "AC is connected but charging hasn't started. Some monitors and hubs can't deliver enough power. Try a different adapter."
        }
        content.sound = .default
        post(id: "external-adapter-charging-error", content: content)
    }

    // MARK: - Overcharged on Launch

    /// Fired once at launch if the battery was charged past the configured limit
    /// while the app or helper was not running.
    func postOverchargedOnLaunch(percent: Int, limit: Int) {
        guard isEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Battery Overcharged"
        content.body = "Battery is at \(percent)% — above your \(limit)% limit. Wattly wasn't running while charging continued past the limit."
        content.sound = .default
        post(id: "overcharged-on-launch", content: content)
    }

    // MARK: - Version Mismatch

    func postVersionMismatch(appVersion: String, helperVersion: String) {
        guard isEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Helper Version Mismatch"
        content.body = "App version \(appVersion) does not match helper version \(helperVersion). Please reinstall the helper."
        content.sound = .default
        post(id: "version-mismatch", content: content)
    }

    // MARK: - Private

    private func post(id: String, content: UNMutableNotificationContent) {
        let request = UNNotificationRequest(
            identifier: "\(BundleIDs.app).\(id)",
            content: content,
            trigger: nil // Deliver immediately
        )
        center?.add(request) { _ in }
    }
}
