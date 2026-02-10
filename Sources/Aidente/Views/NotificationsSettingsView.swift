import SwiftUI

/// Notification settings: enable notifications, smart alerts.
struct NotificationsSettingsView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Form {
                    Section("Notifications") {
                        Toggle("Enable notifications", isOn: $viewModel.notificationsEnabled)
                        Text("Get notified when charge limits are reached, heat protection activates, and calibration progresses.")
                            .scaledFont(.caption)
                            .foregroundStyle(.secondary)

                        Toggle("Smart battery alerts", isOn: $viewModel.smartAlertsEnabled)
                        Text("Occasional alerts for high cycle count, low health, or elevated temperature.")
                            .scaledFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .formStyle(.grouped)
            }
        }
        .navigationTitle("Notifications")
    }
}
