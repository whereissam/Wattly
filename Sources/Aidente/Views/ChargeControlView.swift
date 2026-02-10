import SwiftUI
import AidenteKit

/// Charge control settings: limit, recommended mode, sailing, override.
struct ChargeControlView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            MasonryLayout(columns: 2, spacing: 16) {
                chargeControlCard
                recommendedCareCard
                chargeLimitCard
                sailingModeCard
                dischargeCard
                overrideCard
            }
            .padding(20)
        }
        .navigationTitle("Charge Control")
    }

    // MARK: - Charge Control

    private var chargeControlCard: some View {
        MetricCard(title: "Charge Control", icon: Image(lucide: Lucide.zap), iconColor: .green) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Enable charge control", isOn: Binding(
                    get: { viewModel.experimentalEnabled },
                    set: { viewModel.setExperimentalEnabled($0) }
                ))
                .toggleStyle(.pill)

                Text("Controls charging via SMC keys. Charge control activates immediately when enabled.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)

                if viewModel.experimentalEnabled {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(viewModel.chargeControlEnabled ? .green : .red)
                            .frame(width: 8, height: 8)
                        Text(viewModel.chargeControlEnabled ? "Active" : "Not connected — install helper first")
                            .scaledFont(.caption)
                            .foregroundStyle(viewModel.chargeControlEnabled ? .green : .red)
                    }
                }
            }
        }
    }

    // MARK: - Recommended Battery Care

    private var recommendedCareCard: some View {
        MetricCard(title: "Recommended Battery Care", icon: Image(systemName: "checkmark.seal.fill"), iconColor: .green) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: Binding(
                    get: { viewModel.recommendedModeEnabled },
                    set: { enabled in
                        if enabled {
                            viewModel.enableRecommendedMode()
                        } else {
                            viewModel.disableRecommendedMode()
                        }
                    }
                )) {
                    HStack {
                        Text("Recommended Battery Care")
                        if viewModel.recommendedModeEnabled {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundStyle(.green)
                                .scaledFont(.caption)
                        }
                    }
                }
                .toggleStyle(.pill)

                Text("Applies safe defaults: 80% limit, sailing mode, heat protection.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Charge Limit

    private var chargeLimitCard: some View {
        MetricCard(title: "Charge Limit", icon: Image(systemName: "slider.horizontal.3"), iconColor: .orange) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Charge Limit")
                        .scaledFont(.subheadline, weight: .medium)

                    if viewModel.experimentalEnabled {
                        Text("Experimental")
                            .scaledFont(size: 9, weight: .medium)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.orange.opacity(0.2))
                            .foregroundStyle(.orange)
                            .clipShape(Capsule())
                    }

                    Spacer()

                    Text("\(viewModel.chargeLimitPercent)%")
                        .scaledFont(.subheadline, monospacedDigit: true)
                        .foregroundStyle(.secondary)
                }

                StyledSlider(
                    value: Binding(
                        get: { Double(viewModel.chargeLimitPercent) },
                        set: { viewModel.updateChargeLimit(Int($0)) }
                    ),
                    range: 20...100,
                    step: 5,
                    tint: .orange,
                    disabled: !viewModel.experimentalEnabled
                )

                if viewModel.managedPolicy.isManaged {
                    HStack(spacing: 4) {
                        Image(systemName: "lock.fill")
                            .scaledFont(.caption2)
                            .foregroundStyle(.secondary)
                        if let min = viewModel.managedPolicy.minChargeLimit,
                           let max = viewModel.managedPolicy.maxChargeLimit {
                            Text("Limit restricted by policy (\(min)%–\(max)%)")
                                .scaledFont(.caption2)
                                .foregroundStyle(.secondary)
                        } else if let max = viewModel.managedPolicy.maxChargeLimit {
                            Text("Limit restricted by policy (max \(max)%)")
                                .scaledFont(.caption2)
                                .foregroundStyle(.secondary)
                        } else if let min = viewModel.managedPolicy.minChargeLimit {
                            Text("Limit restricted by policy (min \(min)%)")
                                .scaledFont(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                // Status
                if viewModel.chargeControlEnabled {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(.green)
                            .frame(width: 8, height: 8)
                        Text("Charge control active")
                            .scaledFont(.caption)
                            .foregroundStyle(.green)
                    }
                } else if viewModel.experimentalEnabled {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(.red)
                            .frame(width: 8, height: 8)
                        Text("Helper not connected — install in Settings")
                            .scaledFont(.caption)
                            .foregroundStyle(.red)
                    }
                } else {
                    Text("Enable charge control in Settings to enforce limits.")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }

                if let state = viewModel.controlState {
                    Text(state.statusDescription)
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)

                    if state.confidence == .degraded {
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .scaledFont(.caption2)
                                .foregroundStyle(.yellow)
                            Text("Control confidence degraded")
                                .scaledFont(.caption2)
                                .foregroundStyle(.yellow)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Sailing Mode

    private var sailingModeCard: some View {
        MetricCard(title: "Sailing Mode", icon: Image(systemName: "wind"), iconColor: .cyan) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Enable Sailing Mode", isOn: Binding(
                    get: { viewModel.sailingModeEnabled },
                    set: { viewModel.updateSailingMode($0) }
                ))
                .toggleStyle(.pill)

                Text("Let the battery float in a range instead of hard-stopping at the limit.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)

                if viewModel.sailingModeEnabled {
                    HStack {
                        Text("Spread")
                        Spacer()
                        StyledPicker(
                            selection: Binding(
                                get: { viewModel.sailingSpread },
                                set: { viewModel.updateSailingSpread($0) }
                            ),
                            options: Array(stride(from: 2, through: 15, by: 1)),
                            label: { "\($0)%" }
                        )
                    }

                    Text("Battery will float between \(max(viewModel.chargeLimitPercent - viewModel.sailingSpread, viewModel.hardFloor))% and \(viewModel.chargeLimitPercent)%.")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Discharge

    private var dischargeCard: some View {
        MetricCard(title: "Discharge", icon: Image(systemName: "arrow.down.circle.fill"), iconColor: .orange) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Enable Automatic Discharge", isOn: Binding(
                    get: { viewModel.dischargeEnabled },
                    set: { viewModel.updateDischargeEnabled($0) }
                ))
                .toggleStyle(.pill)
                .disabled(viewModel.isDischargeDisabledByPolicy)

                Text("Actively drain the battery to the charge limit while plugged in using force discharge.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)

                if viewModel.isDischargeDisabledByPolicy {
                    HStack(spacing: 4) {
                        Image(systemName: "lock.fill")
                            .scaledFont(.caption2)
                            .foregroundStyle(.secondary)
                        Text("Disabled by your organization")
                            .scaledFont(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                if viewModel.controlState?.isDischarging == true {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(.orange)
                            .frame(width: 8, height: 8)
                        Text("Discharging to \(viewModel.chargeLimitPercent)%")
                            .scaledFont(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
    }

    // MARK: - Temporary Override

    private var overrideCard: some View {
        MetricCard(title: "Temporary Override", icon: Image(systemName: "clock.arrow.circlepath"), iconColor: .blue) {
            VStack(alignment: .leading, spacing: 8) {
                if let override = viewModel.chargeOverride {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(override.mode == .untilUnplug
                                 ? "Top Up — charging to 100%"
                                 : "Charging to 100%")
                                .scaledFont(.subheadline, weight: .medium)
                            Text(override.remainingDescription)
                                .scaledFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Cancel") {
                            viewModel.cancelChargeOverride()
                        }
                        .buttonStyle(.capsuleSmall)
                    }
                    if override.mode == .untilUnplug {
                        Text("Will revert to \(override.previousLimit)% when you unplug.")
                            .scaledFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Button {
                        viewModel.startTopUp()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "bolt.fill")
                            Text("Top Up to 100%")
                        }
                    }
                    .buttonStyle(.capsule)
                    .disabled(viewModel.batteryStatus?.isACConnected != true)

                    Text("Charge to 100% and automatically revert to your limit when you unplug.")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)

                    Divider()

                    HStack {
                        Text("Timed Override")
                        Spacer()
                        Button("2h") { viewModel.startChargeOverride(hours: 2) }
                            .buttonStyle(.capsuleSmall)
                        Button("4h") { viewModel.startChargeOverride(hours: 4) }
                            .buttonStyle(.capsuleSmall)
                        Button("8h") { viewModel.startChargeOverride(hours: 8) }
                            .buttonStyle(.capsuleSmall)
                    }

                    Text("Temporarily charges to 100% for a fixed duration.")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
