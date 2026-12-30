import SwiftUI
import WattlyKit

/// Full calibration view — AlDente-style vertical list layout.
struct CalibrationDetailView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var showResetConfirmation = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                calibrationSection
                Divider()
                requirementsSection
                Divider()
                resetSection
            }
            .padding(24)
        }
        .navigationTitle("Calibration")
        .onAppear { viewModel.refreshCalibrationPreconditions() }
    }

    // MARK: - Calibration

    private var calibrationSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionRow(Image(lucide: Lucide.rotateCcw), "Calibration Mode",
                       tooltip: "Runs a full charge-discharge-recharge cycle to recalibrate the battery gauge.") {
                if viewModel.isCalibrating {
                    Button("Cancel") {
                        viewModel.cancelCalibration()
                    }
                    .buttonStyle(.destructiveCapsuleSmall)
                } else {
                    Button {
                        viewModel.startCalibration()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "play.fill")
                                .scaledFont(.caption2)
                            Text("Start Calibration")
                        }
                    }
                    .buttonStyle(.capsuleProminentSmall)
                    .disabled(!viewModel.canStartCalibration || viewModel.isCalibrationDisabledByPolicy)
                }
            }

            if viewModel.isCalibrating, let state = viewModel.calibrationState {
                calibrationSteps(state)

                ProgressView(value: state.progress)
                    .tint(.orange)

                StatusPill(text: state.phaseDescription, color: .orange)

                if let remaining = state.estimatedTimeRemaining, remaining > 60 {
                    let hours = Int(remaining) / 3600
                    let minutes = (Int(remaining) % 3600) / 60
                    HStack {
                        Spacer()
                        Text(hours > 0
                             ? "~\(hours)h \(minutes)m remaining"
                             : "~\(minutes)m remaining")
                            .scaledFont(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            } else {
                calibrationStepsPreview

                if let date = viewModel.lastCalibrationDate {
                    let days = Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 0
                    HStack {
                        Spacer()
                        Text("Last Calibration: \(date.formatted(date: .abbreviated, time: .omitted)) (\(days)d ago)")
                            .scaledFont(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    HStack {
                        Spacer()
                        Text("Last Calibration: –")
                            .scaledFont(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: - Calibration Steps

    private func calibrationSteps(_ state: CalibrationController.CalibrationState) -> some View {
        GroupedCard {
            HStack(spacing: 0) {
                calibrationStep(
                    icon: "battery.100percent.bolt", label: "Charge\nto 100%", color: .green,
                    isActive: state.phase == .chargingToFull,
                    isComplete: state.phase == .dischargingToFloor || state.phase == .rechargingToFull || state.phase == .complete
                )
                stepArrow
                calibrationStep(
                    icon: "battery.25percent", label: "Discharge\nto 10%", color: .orange,
                    isActive: state.phase == .dischargingToFloor,
                    isComplete: state.phase == .rechargingToFull || state.phase == .complete
                )
                stepArrow
                calibrationStep(
                    icon: "battery.100percent.bolt", label: "Charge\nto 100%", color: .green,
                    isActive: state.phase == .rechargingToFull,
                    isComplete: state.phase == .complete
                )
                stepArrow
                calibrationStep(
                    icon: "pause.circle.fill", label: "Hold for\n2 hours", color: Brand.accent,
                    isActive: false, isComplete: state.phase == .complete
                )
                stepArrow
                calibrationStep(
                    icon: "battery.50percent", label: "Discharge\nto 80%", color: .orange,
                    isActive: false, isComplete: state.phase == .complete
                )
            }
        }
    }

    private var calibrationStepsPreview: some View {
        GroupedCard {
            HStack(spacing: 0) {
                calibrationStep(icon: "battery.100percent.bolt", label: "Charge to\n100%", color: .green, isActive: false, isComplete: false)
                stepArrow
                calibrationStep(icon: "battery.25percent", label: "Discharge\nto 10%", color: .orange, isActive: false, isComplete: false)
                stepArrow
                calibrationStep(icon: "battery.100percent.bolt", label: "Charge to\n100%", color: .green, isActive: false, isComplete: false)
                stepArrow
                calibrationStep(icon: "pause.circle.fill", label: "Hold for\n2 hours", color: Brand.accent, isActive: false, isComplete: false)
                stepArrow
                calibrationStep(icon: "battery.50percent", label: "Discharge\nto 80%", color: .orange, isActive: false, isComplete: false)
            }
        }
    }

    private func calibrationStep(icon: String, label: String, color: Color, isActive: Bool, isComplete: Bool) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(isComplete ? .green : (isActive ? color : .secondary))
            Text(localized: label)
                .scaledFont(size: 9)
                .multilineTextAlignment(.center)
                .foregroundStyle(isActive ? .primary : .secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var stepArrow: some View {
        Text("→")
            .scaledFont(.caption2)
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 2)
    }

    // MARK: - Requirements

    private var requirementsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(Image(lucide: Lucide.fileText), "Requirements")

            GroupedCard {
                VStack(alignment: .leading, spacing: 8) {
                    requirementRow(met: viewModel.helperInstalled, label: "Helper daemon installed")
                    requirementRow(met: viewModel.experimentalEnabled, label: "Charge control enabled")
                    requirementRow(met: viewModel.chargeControlEnabled, label: "Charge control active")
                    requirementRow(met: viewModel.batteryStatus?.isACConnected == true, label: "AC power connected")
                }
            }

            if viewModel.isCalibrationDisabledByPolicy {
                HStack(spacing: 4) {
                    LockBadge()
                    Text("Calibration disabled by your organization")
                        .scaledFont(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func requirementRow(met: Bool, label: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: met ? "checkmark.circle.fill" : "xmark.circle")
                .scaledFont(.caption)
                .foregroundStyle(met ? .green : .secondary)
            Text(localized: label)
                .scaledFont(.caption)
                .foregroundStyle(met ? .primary : .secondary)
        }
    }

    // MARK: - Reset

    private var resetSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionRow(Image(systemName: "exclamationmark.triangle"), "Charging Reset") {
                Button("Reset to Default") {
                    showResetConfirmation = true
                }
                .buttonStyle(.destructiveCapsuleSmall)
                .disabled(!viewModel.helperInstalled)
            }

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
