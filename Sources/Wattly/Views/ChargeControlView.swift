import SwiftUI
import WattlyKit

/// Charge control: one row per feature (icon, title, ⓘ, control), each
/// followed by a grey panel that says what it is doing right now.
struct ChargeControlView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var limitText = ""
    @FocusState private var limitFocused: Bool

    var body: some View {
        ZStack {
            PageBackground(primary: .green, secondary: .orange)
                .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    chargeLimitBlock
                    if viewModel.supportsDischarge { dischargeRow }
                    sailingBlock
                    heatBlock
                    topUpBlock
                    learnedTopUpBlock
                    calibrationBlock
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .navigationTitle("Charge Control")
    }

    // MARK: - Charge limit

    private var chargeLimitBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            row(icon: "battery.75percent", title: "Charge Limit",
                tip: "Charging stops at this level and the Mac runs on the adapter. Keeping the battery below 100% slows wear.") {
                HStack(spacing: 6) {
                    limitField
                    Text("%")
                        .scaledFont(.body, weight: .medium)
                        .foregroundStyle(.secondary)
                }
            }
            panel {
                VStack(spacing: 8) {
                    StyledSlider(
                        value: Binding(get: { Double(viewModel.chargeLimitPercent) },
                                       set: { viewModel.updateChargeLimit(Int($0)) }),
                        range: 20...100, step: 5, tint: Brand.accent,
                        disabled: !viewModel.experimentalEnabled, suffix: "%", showsValue: false)
                    Text(limitStatus)
                        .scaledFont(.caption, weight: .medium)
                        .foregroundStyle(limitStatusIsWarning ? AnyShapeStyle(.yellow) : AnyShapeStyle(.secondary))
                        .multilineTextAlignment(.center)
                    if viewModel.managedPolicy.isManaged {
                        HStack(spacing: 6) {
                            LockBadge()
                            Text(policyDescription).scaledFont(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    /// Small editable number, like AlDente's "80 %".
    private var limitField: some View {
        TextField("", text: $limitText)
            .textFieldStyle(.plain)
            .multilineTextAlignment(.center)
            .scaledFont(.body, weight: .semibold, monospacedDigit: true)
            .frame(width: 44)
            .padding(.vertical, 4)
            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .focused($limitFocused)
            .disabled(!viewModel.experimentalEnabled)
            .onAppear { limitText = "\(viewModel.chargeLimitPercent)" }
            .onChange(of: viewModel.chargeLimitPercent) { _, v in if !limitFocused { limitText = "\(v)" } }
            .onSubmit(commitLimit)
            .onChange(of: limitFocused) { _, focused in if !focused { commitLimit() } }
    }

    private func commitLimit() {
        guard let v = Int(limitText.trimmingCharacters(in: .whitespaces)) else {
            limitText = "\(viewModel.chargeLimitPercent)"; return
        }
        let stepped = min(100, max(20, (v + 2) / 5 * 5))
        viewModel.updateChargeLimit(stepped)
        limitText = "\(stepped)"
    }

    private var limitStatusIsWarning: Bool {
        !viewModel.chargeControlEnabled || viewModel.controlState?.confidence == .degraded
    }

    private var limitStatus: String {
        if !viewModel.experimentalEnabled { return String(localized: "Enable charge control first to make the slider active.") }
        if !viewModel.chargeControlEnabled { return String(localized: "Helper not connected. Install it in General settings to enforce limits.") }
        if let state = viewModel.controlState, state.confidence == .degraded { return state.statusDescription }
        if viewModel.chargeLimitPercent >= 100 { return String(localized: "No limit: charges to 100%.") }
        return String(localized: "Charging stops at \(viewModel.chargeLimitPercent)%.")
    }

    // MARK: - Discharge

    private var dischargeRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            row(icon: "arrow.down.circle", title: "Automatic Discharge",
                tip: "When the battery is above the limit, run the Mac from the battery even though it is plugged in, until it drops to the limit.") {
                ControlSwitch(isOn: Binding(get: { viewModel.dischargeEnabled },
                                            set: { viewModel.updateDischargeEnabled($0) }),
                              disabled: viewModel.isDischargeDisabledByPolicy, tint: Brand.accent)
            }
            if viewModel.isDischargeDisabledByPolicy {
                panel { panelText(String(localized: "Disabled by your organization")) }
            } else if viewModel.controlState?.isDischarging == true {
                panel { panelText(String(localized: "Discharging to \(viewModel.chargeLimitPercent)% right now.")) }
            }
        }
    }

    // MARK: - Sailing

    private var sailingBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            row(icon: "sailboat", title: "Sailing Mode",
                tip: "Instead of topping up at every small drop, let the battery float a few percent below the limit before charging again. Fewer tiny charge cycles.") {
                ControlSwitch(isOn: Binding(get: { viewModel.sailingModeEnabled },
                                            set: { viewModel.updateSailingMode($0) }), tint: Brand.accent)
            }
            panel {
                if viewModel.sailingModeEnabled {
                    HStack(spacing: 10) {
                        Text("Difference:").scaledFont(.callout, weight: .medium)
                        ValueStepper(value: Binding(get: { viewModel.sailingSpread },
                                                    set: { viewModel.updateSailingSpread($0) }),
                                     range: 2...15, label: { "\($0)%" })
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        Text("Will sail to \(max(viewModel.chargeLimitPercent - viewModel.sailingSpread, viewModel.hardFloor))%.")
                            .scaledFont(.callout, weight: .medium)
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    panelText(String(localized: "Sailing Mode is off."))
                }
            }
        }
    }

    // MARK: - Heat

    private var heatBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            row(icon: "thermometer.sun", title: "Heat Protection",
                tip: "Pause charging while the battery is hot. Heat is what wears a battery fastest.") {
                ControlSwitch(isOn: Binding(get: { viewModel.heatProtectionEnabled },
                                            set: { viewModel.updateHeatProtection($0) }), tint: Brand.accent)
            }
            panel {
                if viewModel.heatProtectionEnabled {
                    HStack(spacing: 10) {
                        Text("Pause charging above").scaledFont(.callout, weight: .medium)
                        ValueStepper(value: Binding(get: { Int(viewModel.heatThresholdCelsius) },
                                                    set: { viewModel.updateHeatThreshold(Double($0)) }),
                                     range: 30...45, label: { "\($0)°C" })
                        Text(currentTemperature)
                            .scaledFont(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    panelText(String(localized: "Heat Protection is off.") + " " + currentTemperature)
                }
            }
        }
    }

    private var currentTemperature: String {
        guard let t = viewModel.batteryStatus?.temperature, t > 0 else { return "" }
        return String(format: String(localized: "Current: %.1f°C"), t)
    }

    // MARK: - Top Up

    private var topUpBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            row(icon: "bolt.badge.clock", title: "Top Up",
                tip: "Charge to 100% once (before a trip), then return to your limit after you unplug, or after the time you pick.") {
                if viewModel.chargeOverride != nil {
                    Button("Cancel") { viewModel.cancelChargeOverride() }
                        .buttonStyle(.destructiveCapsuleSmall)
                } else {
                    HStack(spacing: 6) {
                        ForEach([2, 4, 8], id: \.self) { h in
                            Button("\(h)h") { viewModel.startChargeOverride(hours: h) }
                                .buttonStyle(.capsuleSmall)
                        }
                        Button {
                            viewModel.startTopUp()
                        } label: {
                            Label("Top Up", systemImage: "bolt.fill")
                        }
                        .buttonStyle(.capsuleProminentSmall)
                    }
                    .disabled(viewModel.batteryStatus?.isACConnected != true && !viewModel.isAdapterPluggedIn)
                }
            }
            panel {
                if let override = viewModel.chargeOverride, let readyBy = override.readyBy {
                    panelText(String(localized: "Learned top-up: full by \(readyBy.formatted(date: .omitted, time: .shortened)). Back to \(override.previousLimit)% when you unplug."),
                              tint: .orange)
                } else if let override = viewModel.chargeOverride {
                    panelText(override.mode == .untilUnplug
                              ? String(localized: "Charging to 100% now. It returns to \(override.previousLimit)% after unplug.")
                              : String(localized: "Charging to 100% now. \(override.remainingDescription)"),
                              tint: .orange)
                } else if viewModel.isAdapterPluggedIn {
                    panelText(String(localized: "Not active. Top Up returns to \(viewModel.chargeLimitPercent)% when you unplug."))
                } else {
                    panelText(String(localized: "Connect AC power first to start an override."))
                }
            }
        }
    }

    // MARK: - Learned Top Up

    private var learnedTopUpBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            row(icon: "sunrise", title: "Learned Top Up",
                tip: "Wattly learns when you usually unplug in the morning (weekdays and weekends apart) and charges to 100% just before, so the battery isn't kept full all night. Back to your limit when you unplug.") {
                ControlSwitch(isOn: Binding(get: { viewModel.learnedTopUpEnabled },
                                            set: { viewModel.setLearnedTopUpEnabled($0) }),
                              disabled: !viewModel.experimentalEnabled, tint: Brand.accent)
            }
            panel {
                VStack(spacing: 6) {
                    panelText(learnedStatus)
                    if viewModel.learnedTopUpEnabled, viewModel.helperInstalled, viewModel.helperVersionMismatch {
                        panelText(String(localized: "Reinstall the helper (General) so this also works while the Mac sleeps."),
                                  tint: .orange)
                    }
                }
            }
        }
    }

    private var learnedStatus: String {
        let time: (Date) -> String = { $0.formatted(date: .omitted, time: .shortened) }
        if let override = viewModel.chargeOverride, let readyBy = override.readyBy {
            return String(localized: "Charging to 100% for \(time(readyBy)), when you usually unplug.")
        }
        guard let unplug = viewModel.nextLearnedUnplug else {
            let n = viewModel.learnedMorningsRecorded
            return String(localized: "Learning when you unplug: \(n) of \(UnplugPattern.requiredMornings) mornings so far.")
        }
        let day = Calendar.current.isDateInToday(unplug) ? String(localized: "today") : String(localized: "tomorrow")
        guard viewModel.learnedTopUpEnabled else {
            return String(localized: "You usually unplug around \(time(unplug)). Turn this on to be full by then.")
        }
        let percent = min(viewModel.batteryStatus?.currentPercent ?? viewModel.chargeLimitPercent, viewModel.chargeLimitPercent)
        let start = unplug.addingTimeInterval(-UnplugPattern.leadTime(fromPercent: percent))
        return String(localized: "Next: full by \(time(unplug)) \(day). Charging starts around \(time(start)).")
    }

    // MARK: - Calibration

    private var calibrationBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            row(icon: "slider.horizontal.3", title: "Calibration Mode",
                tip: "Runs a full charge-discharge-recharge cycle to recalibrate the battery gauge. Keep your Mac plugged in throughout.") {
                if viewModel.isCalibrating {
                    Button("Cancel Calibration", role: .destructive) { viewModel.cancelCalibration() }
                        .buttonStyle(.destructiveCapsuleSmall)
                } else {
                    Button {
                        viewModel.startCalibration()
                    } label: {
                        Label("Start Calibration", systemImage: "play.fill")
                    }
                    .buttonStyle(.capsuleSmall)
                    .disabled(!viewModel.canStartCalibration || viewModel.isCalibrationDisabledByPolicy)
                }
            }
            panel {
                HStack(spacing: 6) {
                    calibrationStep("battery.100percent.bolt", "Charge to 100%", phase: 1)
                    stepArrow
                    calibrationStep("battery.25percent", "Discharge to 10%", phase: 2)
                    stepArrow
                    calibrationStep("battery.100percent.bolt", "Charge to 100%", phase: 3)
                    stepArrow
                    calibrationStep("battery.75percent", String(localized: "Back to \(viewModel.chargeLimitPercent)%"), phase: 4)
                }
                .frame(maxWidth: .infinity)
            }
            HStack {
                Spacer()
                Text(lastCalibrationText)
                    .scaledFont(.caption, weight: .medium)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var lastCalibrationText: String {
        if let d = viewModel.lastCalibrationDate {
            return String(localized: "Last calibration: \(d.formatted(date: .abbreviated, time: .omitted))")
        }
        return String(localized: "Last calibration: never")
    }

    private var currentCalibrationPhase: Int? {
        guard viewModel.isCalibrating, let state = viewModel.calibrationState else { return nil }
        let p = state.phaseDescription
        if p.contains("1") { return 1 }
        if p.contains("2") { return 2 }
        if p.contains("3") { return 3 }
        return nil
    }

    private func calibrationStep(_ icon: String, _ title: String, phase: Int) -> some View {
        let active = currentCalibrationPhase == phase
        return VStack(spacing: 5) {
            Image(systemName: icon)
                .scaledFont(.title3)
                .foregroundStyle(active ? Brand.greenBright : .secondary)
            Text(localized: title)
                .scaledFont(.caption2, weight: active ? .semibold : .medium)
                .foregroundStyle(active ? .primary : .secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

    private var stepArrow: some View {
        Image(systemName: "chevron.right")
            .scaledFont(.caption, weight: .semibold)
            .foregroundStyle(.tertiary)
    }

    // MARK: - Building blocks

    /// Icon, title, ⓘ, then the control on the right — no subtitle.
    private func row<Trailing: View>(icon: String, title: String, tip: String,
                                     @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .scaledFont(.callout, weight: .medium)
                .foregroundStyle(.secondary)
                .frame(width: 22)
            Text(localized: title)
                .scaledFont(.body, weight: .semibold)
            TooltipButton(tip)
            Spacer(minLength: 12)
            trailing()
        }
        .padding(.top, 10)
    }

    /// The grey rounded panel under a feature.
    private func panel<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
    }

    private func panelText(_ text: String, tint: Color = .secondary) -> some View {
        Text(text)
            .scaledFont(.callout, weight: .medium)
            .foregroundStyle(tint == .secondary ? AnyShapeStyle(.primary.opacity(0.75)) : AnyShapeStyle(tint))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    private var policyDescription: String {
        if let min = viewModel.managedPolicy.minChargeLimit,
           let max = viewModel.managedPolicy.maxChargeLimit {
            return "Policy range: \(min)%–\(max)%"
        }
        if let max = viewModel.managedPolicy.maxChargeLimit { return "Policy max: \(max)%" }
        if let min = viewModel.managedPolicy.minChargeLimit { return "Policy min: \(min)%" }
        return "Managed configuration is active"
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
                    .fill(isOn ? Brand.accent : Color.primary.opacity(0.12))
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
