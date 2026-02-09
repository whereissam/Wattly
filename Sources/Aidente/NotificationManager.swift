import Foundation
import UserNotifications
import AidenteKit

/// Thin wrapper around UNUserNotificationCenter for all app notifications.
final class NotificationManager: @unchecked Sendable {

    static let shared = NotificationManager()

    private let center = UNUserNotificationCenter.current()

    private init() {}

    /// Request notification authorization for alerts and sounds.
    func requestAuthorization() {
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Whether notifications are enabled in user preferences.
    private var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: "notificationsEnabled")
    }

    // MARK: - Charge Limit

    func postChargeLimitReached(percent: Int) {
        guard isEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Charge Limit Reached"
        content.body = "Battery at \(percent)% — charging paused."
        content.sound = .default
        post(id: "charge-limit-reached", content: content)
    }

    // MARK: - Heat Protection

    func postHeatProtectionTriggered(temperature: Double) {
        guard isEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Heat Protection Active"
        content.body = String(format: "Charging paused — battery temperature %.1f°C.", temperature)
        content.sound = .default
        post(id: "heat-protection-triggered", content: content)
    }

    func postHeatProtectionCleared() {
        guard isEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Heat Protection Cleared"
        content.body = "Temperature returned to normal — charging resumed."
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
            identifier: "com.aidente.\(id)",
            content: content,
            trigger: nil // Deliver immediately
        )
        center.add(request) { _ in }
    }
}
