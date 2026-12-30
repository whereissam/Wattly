import SwiftUI
import WattlyKit

/// Calibration progress UI shown in Advanced preferences.
struct CalibrationView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if viewModel.isCalibrating, let state = viewModel.calibrationState {
                // Phase indicators
                HStack(spacing: 12) {
                    phaseIndicator(
                        label: "Charge",
                        icon: "bolt.fill",
                        isActive: state.phase == .chargingToFull,
                        isComplete: state.phase == .dischargingToFloor
                            || state.phase == .rechargingToFull
                            || state.phase == .complete
                    )
                    Image(systemName: "chevron.right")
                        .scaledFont(.caption2)
                        .foregroundStyle(.secondary)
                    phaseIndicator(
                        label: "Discharge",
                        icon: "arrow.down",
                        isActive: state.phase == .dischargingToFloor,
                        isComplete: state.phase == .rechargingToFull
                            || state.phase == .complete
                    )
                    Image(systemName: "chevron.right")
                        .scaledFont(.caption2)
                        .foregroundStyle(.secondary)
                    phaseIndicator(
                        label: "Recharge",
                        icon: "bolt.fill",
                        isActive: state.phase == .rechargingToFull,
                        isComplete: state.phase == .complete
                    )
                }

                // Progress bar
                ProgressView(value: state.progress)
                    .tint(.orange)

                // Description + time estimate
                Text(localized: state.phaseDescription)
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)

                if let remaining = state.estimatedTimeRemaining, remaining > 60 {
                    let hours = Int(remaining) / 3600
                    let minutes = (Int(remaining) % 3600) / 60
                    Text(hours > 0
                         ? "~\(hours)h \(minutes)m remaining"
                         : "~\(minutes)m remaining")
                        .scaledFont(.caption2)
                        .foregroundStyle(.tertiary)
                }

                // Cancel button
                Button("Cancel Calibration", role: .destructive) {
                    viewModel.cancelCalibration()
                }
                .buttonStyle(.destructiveCapsuleSmall)
            } else {
                // Not calibrating — show start button + info
                Text("Runs a full charge-discharge-recharge cycle to recalibrate the battery gauge.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .scaledFont(.caption2)
                        .foregroundStyle(.yellow)
                    Text("Keep your Mac plugged in throughout calibration.")
                        .scaledFont(.caption2)
                        .foregroundStyle(.secondary)
                }

                Button("Start Calibration") {
                    viewModel.startCalibration()
                }
                .buttonStyle(.capsuleProminent)
                .disabled(!viewModel.canStartCalibration || viewModel.isCalibrationDisabledByPolicy)

                if viewModel.isCalibrationDisabledByPolicy {
                    HStack(spacing: 4) {
                        Image(systemName: "lock.fill")
                            .scaledFont(.caption2)
                            .foregroundStyle(.secondary)
                        Text("Calibration disabled by your organization")
                            .scaledFont(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else if !viewModel.helperInstalled {
                    Text("Install the helper daemon first (below).")
                        .scaledFont(.caption2)
                        .foregroundStyle(.orange)
                } else if !viewModel.experimentalEnabled {
                    Text("Enable charge control in Experimental Features (above).")
                        .scaledFont(.caption2)
                        .foregroundStyle(.orange)
                } else if !viewModel.chargeControlEnabled {
                    Text("Turn on \"Pause Charging\" in the popover first.")
                        .scaledFont(.caption2)
                        .foregroundStyle(.orange)
                } else if viewModel.batteryStatus?.isACConnected != true {
                    Text("Connect AC power to start.")
                        .scaledFont(.caption2)
                        .foregroundStyle(.orange)
                }

                if let preconditions = viewModel.calibrationPreconditions,
                   !preconditions.allMet {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(preconditions.failureReasons, id: \.self) { reason in
                            HStack(spacing: 4) {
                                Image(systemName: "xmark.circle.fill")
                                    .scaledFont(.caption2)
                                    .foregroundStyle(.red)
                                Text(localized: reason)
                                    .scaledFont(.caption2)
                                    .foregroundStyle(.red)
                            }
                        }
                    }
                }
            }
        }
    }

    private func phaseIndicator(label: String, icon: String, isActive: Bool, isComplete: Bool) -> some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(isComplete ? .green : (isActive ? .orange : .gray.opacity(0.3)))
                    .frame(width: 24, height: 24)
                Image(systemName: isComplete ? "checkmark" : icon)
                    .scaledFont(size: 10, weight: .bold)
                    .foregroundStyle(.white)
            }
            Text(localized: label)
                .scaledFont(size: 9)
                .foregroundStyle(isActive ? .primary : .secondary)
        }
    }
}
