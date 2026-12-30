import SwiftUI

/// Notification settings — AlDente-style vertical list layout.
struct NotificationsSettingsView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        SettingsPage {
            notificationsSection
            smartAlertsSection
            healthReportSection
        }
        .navigationTitle("Notifications")
    }

    // MARK: - Notifications

    private var notificationsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionToggleRow(Image(lucide: Lucide.bell), "Notifications",
                             tooltip: "Get notified when charge limits are reached, heat protection activates, and calibration progresses.",
                             isOn: $viewModel.notificationsEnabled)

            StatusPill(text: viewModel.notificationsEnabled
                       ? "When the limit is reached, heat protection kicks in, or calibration moves on."
                       : "Notifications are off.",
                       color: .secondary)
        }
    }

    // MARK: - Smart Alerts

    private var smartAlertsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionToggleRow(Image(systemName: "brain.head.profile"), "Smart Alerts",
                             tooltip: "Occasional alerts for high cycle count, low health, or elevated temperature.",
                             isOn: $viewModel.smartAlertsEnabled)

            StatusPill(text: viewModel.smartAlertsEnabled
                       ? "Now and then, when cycles run high, health drops, or the battery runs hot."
                       : "Smart Alerts are off.",
                       color: .secondary)
        }
    }

    // MARK: - Health Report

    private var healthReportSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionToggleRow(Image(systemName: "calendar"), "Health Report",
                             tooltip: "A periodic summary of your battery's health change, cycles, average stress, and charge sessions.",
                             isOn: $viewModel.healthReportEnabled)

            if viewModel.healthReportEnabled {
                HStack(spacing: 10) {
                    Text("Send a summary")
                        .scaledFont(.callout, weight: .medium)
                    PillSegmentedPicker(
                        selection: $viewModel.healthReportInterval,
                        options: ["weekly", "monthly"],
                        label: { $0 == "weekly" ? "Weekly" : "Monthly" }
                    )
                }
                .settingsPanel()
            } else {
                StatusPill(text: "A weekly or monthly summary of health, cycles and charging. Off.",
                           color: .secondary)
            }
        }
    }
}
