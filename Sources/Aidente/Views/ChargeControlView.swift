import SwiftUI
import AidenteKit

/// Charge control settings — custom control surface aligned with the app design system.
struct ChargeControlView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ZStack {
            chargeControlBackground
                .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    overviewCard
                    chargeLimitSection
                    HStack(alignment: .top, spacing: 18) {
                        automaticDischargeSection
                        sailingModeSection
                    }
                    overrideSection
                }
                .padding(20)
            }
        }
        .navigationTitle("Charge Control")
    }

    // MARK: - Overview

    private var overviewCard: some View {
        controlCard(tint: .green) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Charge strategy")
                            .scaledFont(.caption, weight: .semibold)
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)

                        Text(activeStrategyTitle)
                            .scaledFont(size: 26, weight: .semibold, design: .rounded)

                        Text(activeStrategySubtitle)
                            .scaledFont(.callout, weight: .medium)
                            .foregroundStyle(.primary.opacity(0.72))
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 8) {
                        strategyBadge(title: "Limit \(viewModel.chargeLimitPercent)%", tint: .green)

                        if viewModel.sailingModeEnabled {
                            strategyBadge(title: "Sailing ±\(viewModel.sailingSpread)%", tint: .yellow)
                        }

                        if viewModel.controlState?.isDischarging == true {
                            strategyBadge(title: "Discharging", tint: .orange)
                        }
                    }
                }

                HStack(spacing: 10) {
                    strategyStat(
                        title: "Current limit",
                        value: "\(viewModel.chargeLimitPercent)%",
                        tint: .green
                    )
                    strategyStat(
                        title: "Floor",
                        value: "\(viewModel.hardFloor)%",
                        tint: .blue
                    )
                    strategyStat(
                        title: "Override",
                        value: viewModel.chargeOverride == nil ? "Off" : "Active",
                        tint: viewModel.chargeOverride == nil ? .secondary : .orange
                    )
                }
            }
        }
    }

    // MARK: - Charge Limit

    private var chargeLimitSection: some View {
        controlCard(tint: .green) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 16) {
                    controlCardHeader(
                        icon: Image(systemName: "battery.100percent"),
                        title: "Charge Limit",
                        subtitle: "The maximum charge level Aidente should hold."
                    )

                    Spacer()

                    VStack(alignment: .trailing, spacing: 4) {
                        Text("\(viewModel.chargeLimitPercent)%")
                            .scaledFont(size: 28, weight: .semibold, design: .rounded, monospacedDigit: true)
                        Text(viewModel.experimentalEnabled ? "Adjustable now" : "Charge control disabled")
                            .scaledFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                StyledSlider(
                    value: Binding(
                        get: { Double(viewModel.chargeLimitPercent) },
                        set: { viewModel.updateChargeLimit(Int($0)) }
                    ),
                    range: 20...100,
                    step: 5,
                    tint: .green,
                    disabled: !viewModel.experimentalEnabled,
                    suffix: "%"
                )

                HStack(spacing: 10) {
                    inlineInfoPill(
                        icon: "arrow.left.and.right",
                        text: "Holding at \(viewModel.chargeLimitPercent)%",
                        tint: .green
                    )

                    if viewModel.sailingModeEnabled {
                        inlineInfoPill(
                            icon: "sailboat",
                            text: "Range \(max(viewModel.chargeLimitPercent - viewModel.sailingSpread, viewModel.hardFloor))-\(viewModel.chargeLimitPercent)%",
                            tint: .yellow
                        )
                    }
                }

                if !viewModel.chargeControlEnabled {
                    statusPanel(
                        text: viewModel.experimentalEnabled
                            ? "Helper not connected. Install it in General settings to enforce limits."
                            : "Enable charge control first to make the slider active.",
                        tint: .secondary
                    )
                } else if let state = viewModel.controlState {
                    statusPanel(
                        text: state.statusDescription,
                        tint: state.confidence == .degraded ? .yellow : .green
                    )
                }

                if viewModel.managedPolicy.isManaged {
                    HStack(spacing: 6) {
                        LockBadge()
                        Text(policyDescription)
                            .scaledFont(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: - Automatic Discharge

    private var automaticDischargeSection: some View {
        controlCard(tint: .orange) {
            VStack(alignment: .leading, spacing: 14) {
                toggleHeader(
                    icon: Image(systemName: "arrow.down.circle"),
                    title: "Automatic Discharge",
                    subtitle: "Actively drain back to the limit while plugged in.",
                    isOn: Binding(
                        get: { viewModel.dischargeEnabled },
                        set: { viewModel.updateDischargeEnabled($0) }
                    ),
                    disabled: viewModel.isDischargeDisabledByPolicy,
                    tint: .orange
                )

                if viewModel.isDischargeDisabledByPolicy {
                    statusPanel(text: "Disabled by your organization", tint: .secondary)
                } else if viewModel.controlState?.isDischarging == true {
                    statusPanel(text: "Discharging to \(viewModel.chargeLimitPercent)% right now.", tint: .orange)
                } else {
                    Text("When enabled, Aidente can actively drain excess charge instead of waiting for natural use.")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    // MARK: - Sailing Mode

    private var sailingModeSection: some View {
        controlCard(tint: .blue) {
            VStack(alignment: .leading, spacing: 14) {
                toggleHeader(
                    icon: Image(systemName: "sailboat"),
                    title: "Sailing Mode",
                    subtitle: "Float inside a range instead of pinning a single hard stop.",
                    isOn: Binding(
                        get: { viewModel.sailingModeEnabled },
                        set: { viewModel.updateSailingMode($0) }
                    ),
                    tint: .blue
                )

                if viewModel.sailingModeEnabled {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Spread")
                                .scaledFont(.caption, weight: .semibold)
                                .foregroundStyle(.secondary)
                            Text("Battery floats between \(max(viewModel.chargeLimitPercent - viewModel.sailingSpread, viewModel.hardFloor))% and \(viewModel.chargeLimitPercent)%.")
                                .scaledFont(.caption)
                                .foregroundStyle(.secondary)
                        }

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
                } else {
                    statusPanel(text: "Sailing Mode is off. The charge limit acts as a direct cap.", tint: .secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    // MARK: - Override

    private var overrideSection: some View {
        controlCard(tint: .orange) {
            VStack(alignment: .leading, spacing: 14) {
                controlCardHeader(
                    icon: Image(systemName: "bolt.badge.clock"),
                    title: "Temporary Override",
                    subtitle: "Charge to 100%, then automatically return to your preferred limit."
                )

            if let override = viewModel.chargeOverride {
                    HStack(spacing: 10) {
                        inlineInfoPill(
                            icon: "bolt.fill",
                            text: override.mode == .untilUnplug ? "Top Up Active" : "Override Active",
                            tint: .orange
                        )
                        Spacer()

                    Button("Cancel") {
                        viewModel.cancelChargeOverride()
                    }
                    .buttonStyle(.destructiveCapsuleSmall)
                    }

                    statusPanel(
                        text: override.mode == .untilUnplug
                            ? "Charging to 100% now. It returns to \(override.previousLimit)% after unplug."
                            : "Charging to 100% now. \(override.remainingDescription)",
                        tint: .orange
                    )
            } else {
                    HStack(spacing: 10) {
                    Button {
                        viewModel.startTopUp()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "bolt.fill")
                                .scaledFont(.caption2)
                            Text("Top Up")
                        }
                    }
                    .buttonStyle(.capsuleSmall)
                    .disabled(viewModel.batteryStatus?.isACConnected != true)

                        Spacer()

                        HStack(spacing: 8) {
                            Text("Timed")
                                .scaledFont(.caption, weight: .semibold)
                                .foregroundStyle(.secondary)
                            Button("2h") { viewModel.startChargeOverride(hours: 2) }
                                .buttonStyle(.capsuleSmall)
                            Button("4h") { viewModel.startChargeOverride(hours: 4) }
                                .buttonStyle(.capsuleSmall)
                            Button("8h") { viewModel.startChargeOverride(hours: 8) }
                                .buttonStyle(.capsuleSmall)
                        }
                    }

                    statusPanel(
                        text: viewModel.batteryStatus?.isACConnected == true
                            ? "Use Top Up for an immediate full charge, or pick a timed window."
                            : "Connect AC power first to start an override.",
                        tint: viewModel.batteryStatus?.isACConnected == true ? .secondary : .yellow
                    )
                }
            }
        }
    }

    // MARK: - Helpers

    private var activeStrategyTitle: String {
        if viewModel.chargeOverride != nil { return "Temporary full charge" }
        if viewModel.controlState?.isDischarging == true { return "Returning to your limit" }
        if viewModel.sailingModeEnabled { return "Battery is sailing" }
        return "Battery protection is active"
    }

    private var activeStrategySubtitle: String {
        if let state = viewModel.controlState {
            return state.statusDescription
        }
        return "Aidente manages charging around your configured battery care rules."
    }

    private var policyDescription: String {
        if let min = viewModel.managedPolicy.minChargeLimit,
           let max = viewModel.managedPolicy.maxChargeLimit {
            return "Policy range: \(min)%–\(max)%"
        }
        if let max = viewModel.managedPolicy.maxChargeLimit {
            return "Policy max: \(max)%"
        }
        if let min = viewModel.managedPolicy.minChargeLimit {
            return "Policy min: \(min)%"
        }
        return "Managed configuration is active"
    }

    private var chargeControlBackground: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)

            LinearGradient(
                colors: [
                    Color.green.opacity(0.08),
                    .clear,
                    Color.orange.opacity(0.05)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(Color.green.opacity(0.08))
                .frame(width: 420, height: 420)
                .blur(radius: 100)
                .offset(x: -260, y: -180)
        }
    }

    private func controlCard<Content: View>(tint: Color, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    tint.opacity(0.08),
                                    .white.opacity(0.02),
                                    .clear
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            .white.opacity(0.18),
                            tint.opacity(0.14),
                            .white.opacity(0.06)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: tint.opacity(0.1), radius: 18, x: 0, y: 8)
    }

    private func controlCardHeader(icon: Image, title: String, subtitle: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.white.opacity(0.07))
                icon
                    .scaledFont(.subheadline, weight: .semibold)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .scaledFont(.headline, weight: .medium)
                Text(subtitle)
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func toggleHeader(icon: Image, title: String, subtitle: String, isOn: Binding<Bool>, disabled: Bool = false, tint: Color) -> some View {
        HStack(alignment: .center, spacing: 12) {
            controlCardHeader(icon: icon, title: title, subtitle: subtitle)
            Spacer()
            ControlSwitch(isOn: isOn, disabled: disabled, tint: tint)
        }
    }

    private func strategyBadge(title: String, tint: Color) -> some View {
        Text(title)
            .scaledFont(.caption, weight: .semibold)
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(tint.opacity(0.12))
            )
    }

    private func strategyStat(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .scaledFont(.caption2, weight: .semibold)
                .foregroundStyle(.secondary)
            Text(value)
                .scaledFont(.callout, weight: .semibold, monospacedDigit: true)
                .foregroundStyle(tint == .secondary ? .primary : tint)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.white.opacity(0.045))
        )
    }

    private func statusPanel(text: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(tint.opacity(0.95))
                .frame(width: 7, height: 7)
            Text(text)
                .scaledFont(.caption, weight: .medium)
                .foregroundStyle(tint == .secondary ? .secondary : tint)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(tint.opacity(0.08))
        )
    }

    private func inlineInfoPill(icon: String, text: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .scaledFont(.caption2, weight: .semibold)
            Text(text)
                .scaledFont(.caption, weight: .medium)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            Capsule()
                .fill(tint.opacity(0.1))
        )
    }
}

private struct ControlSwitch: View {
    @Binding var isOn: Bool
    var disabled: Bool = false
    let tint: Color

    var body: some View {
        Button {
            guard !disabled else { return }
            withAnimation(.snappy(duration: 0.18, extraBounce: 0)) {
                isOn.toggle()
            }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? tint : .white.opacity(0.12))
                    .frame(width: 46, height: 28)

                Circle()
                    .fill(.white)
                    .frame(width: 22, height: 22)
                    .padding(3)
                    .shadow(color: .black.opacity(0.15), radius: 4, x: 0, y: 2)
            }
            .opacity(disabled ? 0.45 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isOn ? "Enabled" : "Disabled")
        .accessibilityAddTraits(.isButton)
    }
}
