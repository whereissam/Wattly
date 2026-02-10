import SwiftUI

/// Notification settings: enable notifications, smart alerts.
struct NotificationsSettingsView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            MasonryLayout(columns: 2, spacing: 16) {
                notificationsCard
                smartAlertsCard
            }
            .padding(20)
        }
        .navigationTitle("Notifications")
    }

    // MARK: - Notifications

    private var notificationsCard: some View {
        MetricCard(title: "Notifications", icon: Image(lucide: Lucide.bell), iconColor: .orange) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Enable notifications", isOn: $viewModel.notificationsEnabled)
                    .toggleStyle(.pill)

                Text("Get notified when charge limits are reached, heat protection activates, and calibration progresses.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Smart Alerts

    private var smartAlertsCard: some View {
        MetricCard(title: "Smart Alerts", icon: Image(systemName: "brain.head.profile.fill"), iconColor: .purple) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Smart battery alerts", isOn: $viewModel.smartAlertsEnabled)
                    .toggleStyle(.pill)

                Text("Occasional alerts for high cycle count, low health, or elevated temperature.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
