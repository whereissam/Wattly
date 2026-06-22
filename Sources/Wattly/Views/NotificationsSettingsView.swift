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
}
