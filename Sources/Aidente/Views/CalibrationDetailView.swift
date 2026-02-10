import SwiftUI
import AidenteKit

/// Full calibration view with controls and status for the sidebar.
struct CalibrationDetailView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Form {
                    Section("Battery Calibration") {
                        CalibrationView(viewModel: viewModel)
                    }

                    Section("About Calibration") {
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

                    Section("Charging Reset") {
                        Button("Reset Charging to Default") {
                            showResetConfirmation = true
                        }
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
                .formStyle(.grouped)
            }
        }
        .navigationTitle("Calibration")
        .onAppear { viewModel.refreshCalibrationPreconditions() }
    }

    @State private var showResetConfirmation = false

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
