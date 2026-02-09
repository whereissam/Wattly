import SwiftUI
import AidenteKit

/// Compact menu bar popover with battery status, limit slider, and quick actions.
struct CompactPopover: View {
    @ObservedObject var viewModel: AppViewModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 10) {
            // Battery status header
            HStack {
                Text("\(viewModel.batteryStatus?.currentPercent ?? 0)%")
                    .font(.system(size: 24, weight: .medium, design: .rounded))
                    .monospacedDigit()

                Spacer()

                Text(viewModel.batteryStatus.map {
                    String(format: "%.0f%% health", $0.healthPercent)
                } ?? "-- health")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Heat protection banner
            if viewModel.controlState?.isHeatProtectionActive == true {
                HStack(spacing: 4) {
                    Image(systemName: "thermometer.sun.fill")
                        .font(.caption2)
                        .foregroundStyle(.red)
                    Text("Heat protection active")
                        .font(.caption2)
                        .foregroundStyle(.red)
                    Spacer()
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 8)
                .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
            }

            // Calibration banner
            if viewModel.isCalibrating, let calState = viewModel.calibrationState {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                    Text(calState.phaseDescription)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                    Spacer()
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 8)
                .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
            }

            // Charge limit slider
            if viewModel.experimentalEnabled {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Limit")
                            .font(.caption.weight(.medium))
                        Spacer()
                        Text("\(viewModel.chargeLimitPercent)%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Slider(
                        value: Binding(
                            get: { Double(viewModel.chargeLimitPercent) },
                            set: { viewModel.updateChargeLimit(Int($0)) }
                        ),
                        in: 20...100,
                        step: 5
                    )
                }
            }

            Divider()

            // Action buttons
            HStack {
                Button {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    Text("Open Aidente")
                        .font(.caption)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    viewModel.onQuit()
                    NSApp.terminate(nil)
                } label: {
                    Text("Quit")
                        .font(.caption)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
    }
}
