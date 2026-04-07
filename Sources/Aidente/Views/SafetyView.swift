import SwiftUI

/// Safety settings — AlDente-style vertical list layout.
struct SafetyView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                heatProtectionSection
                Divider()
                dischargeProtectionSection
                Divider()
                onQuitSection
            }
            .padding(24)
        }
        .navigationTitle("Safety")
    }

    // MARK: - Heat Protection

    private var heatProtectionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionToggleRow(Image(systemName: "flame"), "Heat Protection",
                             tooltip: "Automatically pause charging when battery temperature is too high.",
                             isOn: Binding(
                                get: { viewModel.heatProtectionEnabled },
                                set: { viewModel.updateHeatProtection($0) }
                             ))

            if viewModel.heatProtectionEnabled {
                GroupedCard {
                    HStack {
                        Image(systemName: "thermometer.medium")
                            .scaledFont(.caption, weight: .semibold)
                            .foregroundStyle(.secondary)
                        Text("Temperature Threshold")
                            .scaledFont(.caption, weight: .medium)
                        Spacer()
                        StyledPicker(
                            selection: Binding(
                                get: { viewModel.heatThresholdCelsius },
                                set: { viewModel.updateHeatThreshold($0) }
                            ),
                            options: Array(stride(from: 30.0, through: 45.0, by: 1.0)),
                            label: { "\(Int($0))\u{00B0}C" }
                        )
                    }
                }

                if viewModel.controlState?.isHeatProtectionActive == true {
                    StatusPill(text: "Charging paused — temperature too high.", color: .red)
                }
            } else {
                StatusPill(text: "Heat protection deactivated.", color: .secondary)
            }
        }
    }

    // MARK: - Discharge Protection

    private var dischargeProtectionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionRow(Image(systemName: "shield"), "Discharge Protection",
                       tooltip: "Battery will never be drained below this level.") {
                StyledPicker(
                    selection: Binding(
                        get: { viewModel.hardFloor },
                        set: { viewModel.updateHardFloor($0) }
                    ),
                    options: [10, 15, 20, 25, 30],
                    label: { "\($0)%" }
                )
            }

            Text("Hard floor prevents battery from draining below the set level.")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - On Quit

    private var onQuitSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionToggleRow(Image(systemName: "powerplug"), "Reset on Quit",
                             tooltip: "Reset charging to default when app quits.",
                             isOn: $viewModel.autoResetOnQuit)
        }
    }
}
