import SwiftUI

/// Notification settings — AlDente-style vertical list layout.
struct NotificationsSettingsView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                notificationsSection
                Divider()
                smartAlertsSection
                Divider()
                healthReportSection
            }
            .padding(24)
        }
        .navigationTitle("Notifications")
    }

    // MARK: - Notifications

    private var notificationsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionToggleRow(Image(lucide: Lucide.bell), "Notifications",
                             tooltip: "Get notified when charge limits are reached, heat protection activates, and calibration progresses.",
                             isOn: $viewModel.notificationsEnabled)

            if viewModel.notificationsEnabled {
                StatusPill(text: "Notifications enabled.", color: .secondary)
            }
        }
    }

    // MARK: - Smart Alerts

    private var smartAlertsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionToggleRow(Image(systemName: "brain.head.profile"), "Smart Alerts",
                             tooltip: "Occasional alerts for high cycle count, low health, or elevated temperature.",
                             isOn: $viewModel.smartAlertsEnabled)

            if viewModel.smartAlertsEnabled {
                StatusPill(text: "Smart battery alerts active.", color: .secondary)
            }
        }
    }

    // MARK: - Health Report

    private var healthReportSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionToggleRow(Image(systemName: "calendar"), "Health Report",
                             tooltip: "A periodic summary of your battery's health change, cycles, average stress, and charge sessions.",
                             isOn: $viewModel.healthReportEnabled)

            if viewModel.healthReportEnabled {
                SectionRow(Image(systemName: "clock"), "Frequency") {
                    PillSegmentedPicker(
                        selection: $viewModel.healthReportInterval,
                        options: ["weekly", "monthly"],
                        label: { $0 == "weekly" ? "Weekly" : "Monthly" }
                    )
                }
            }
        }
    }
}
