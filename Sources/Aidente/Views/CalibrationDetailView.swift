import SwiftUI
import AidenteKit

/// Full calibration view with controls and status for the sidebar.
struct CalibrationDetailView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var showResetConfirmation = false

    var body: some View {
        ScrollView {
            MasonryLayout(columns: 2, spacing: 16) {
                calibrationCard
                requirementsCard
                resetCard
            }
            .padding(20)
        }
        .navigationTitle("Calibration")
        .onAppear { viewModel.refreshCalibrationPreconditions() }
    }

    // MARK: - Calibration

    private var calibrationCard: some View {
        MetricCard(title: "Battery Calibration", icon: Image(lucide: Lucide.rotateCcw), iconColor: .orange) {
            CalibrationView(viewModel: viewModel)
        }
    }

    // MARK: - Requirements

    private var requirementsCard: some View {
        MetricCard(title: "About Calibration", icon: Image(systemName: "info.circle"), iconColor: .blue) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Calibration runs a full charge-discharge-recharge cycle to recalibrate the battery gauge. This helps macOS report more accurate battery percentages.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 6) {
                    requirementRow(
                        met: viewModel.helperInstalled,
                        label: "Helper daemon installed"
                    )
                    requirementRow(
                        met: viewModel.experimentalEnabled,
                        label: "Experimental features enabled"
                    )
                    requirementRow(
                        met: viewModel.chargeControlEnabled,
                        label: "Charge control active"
                    )
                    requirementRow(
                        met: viewModel.batteryStatus?.isACConnected == true,
                        label: "AC power connected"
                    )
                }
            }
        }
    }

    // MARK: - Charging Reset

    private var resetCard: some View {
        MetricCard(title: "Charging Reset", icon: Image(systemName: "arrow.counterclockwise"), iconColor: .red) {
            VStack(alignment: .leading, spacing: 8) {
                Button("Reset Charging to Default") {
                    showResetConfirmation = true
                }
                .buttonStyle(.destructiveCapsule)
                .disabled(!viewModel.helperInstalled)

                Text("Resets all SMC charging keys to factory defaults.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }
            .confirmationDialog("Reset Charging?",
                                isPresented: $showResetConfirmation,
                                titleVisibility: .visible) {
                Button("Reset to Default", role: .destructive) {
                    viewModel.resetChargingToDefault()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will reset all charging controls (charge limit, inhibit, force discharge) to factory defaults.")
            }
        }
    }

    private func requirementRow(met: Bool, label: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: met ? "checkmark.circle.fill" : "xmark.circle")
                .scaledFont(.caption)
                .foregroundStyle(met ? .green : .secondary)
            Text(label)
                .scaledFont(.caption)
                .foregroundStyle(met ? .primary : .secondary)
        }
    }
}
