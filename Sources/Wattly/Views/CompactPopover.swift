import SwiftUI
import WattlyKit

/// Menu bar popover. A calm layout: the number, one status line, one card for the
/// limit, one for mode and one-tap actions, and a footer. No background of
/// its own: the popover's material shows edge to edge, arrow included.
struct CompactPopover: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var showStats = false
    @State private var showTimeline = false

    var body: some View {
        VStack(spacing: 12) {
            bannerStack
            headerSection

            if showStats {
                hairline
                statsContent
            } else {
                actionPills
                if let explanation {
                    explanationCard(explanation)
                }
                limitSlider
                if viewModel.experimentalEnabled {
                    hairline
                    modeCard
                }
            }

            hairline
            footerSection
        }
        .padding(16)
        .frame(width: 320)
    }

    // MARK: - Banners

    @ViewBuilder
    private var bannerStack: some View {
        if viewModel.managedPolicy.isManaged {
            banner(icon: "lock.fill", text: "Managed by your organization", tint: .secondary)
        }

        if viewModel.hasSessionConflict {
            HStack(spacing: 6) {
                Image(systemName: "person.2.fill")
                    .foregroundStyle(.secondary)
                Text("Another session is controlling charging")
                    .scaledFont(.caption)
                Spacer(minLength: 6)
                Button("Take Control") {
                    viewModel.takeSessionControl()
                }
                .buttonStyle(.capsuleProminentSmall)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }

        if viewModel.isCalibrating, let calState = viewModel.calibrationState {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .foregroundStyle(Brand.greenBright)
                    Text(localized: calState.phaseDescription)
                        .scaledFont(.caption, weight: .medium)
                }
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule().fill(Brand.accentFill)
                            .frame(width: max(6, proxy.size.width * min(max(calState.progress, 0), 1)))
                    }
                }
                .frame(height: 5)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func banner(icon: String, text: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(tint)
            Text(localized: text)
                .scaledFont(.caption)
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    /// One quiet rule between sections; no nested cards.
    private var hairline: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(height: 1)
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(viewModel.batteryStatus?.currentPercent ?? 0)%")
                    .scaledFont(size: 40, weight: .semibold, design: .rounded, monospacedDigit: true)
                    .contentTransition(.numericText())

                HStack(spacing: 6) {
                    Image(systemName: viewModel.batteryStatus?.isACConnected == true ? "powerplug.fill" : "battery.75percent")
                        .scaledFont(.caption2, weight: .semibold)
                        .foregroundStyle(viewModel.batteryStatus?.isCharging == true ? AnyShapeStyle(Brand.greenBright) : AnyShapeStyle(.secondary))
                    Text(localized: statusHeadline)
                        .scaledFont(.caption, weight: .medium)
                        .foregroundStyle(.secondary)
                    // The raw gauge reading, as a quiet aside rather than a second big number.
                    if viewModel.showHardwarePercent,
                       let raw = viewModel.batteryStatus?.rawPercent,
                       raw != viewModel.batteryStatus?.currentPercent {
                        Text("· HW \(raw)%")
                            .scaledFont(.caption, monospacedDigit: true)
                            .foregroundStyle(.tertiary)
                            .help("Raw battery gauge reading; macOS shows a smoothed value")
                    }
                    if viewModel.controlState?.confidence == .degraded {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .scaledFont(.caption2)
                            .foregroundStyle(.yellow)
                            .help("macOS may be overriding charge control")
                    }
                }
            }

            Spacer(minLength: 0)

            if let status = viewModel.batteryStatus {
                ZStack {
                    Circle()
                        .stroke(Color.primary.opacity(0.08), lineWidth: 4)
                    Circle()
                        .trim(from: 0, to: status.healthPercent / 100.0)
                        .stroke(status.healthPercent >= 80 ? Brand.accent : healthColor(status.healthPercent),
                                style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("\(Int(status.healthPercent))%")
                            .scaledFont(size: 12, weight: .semibold, monospacedDigit: true)
                        Text("Health")
                            .scaledFont(size: 8, weight: .medium)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 50, height: 50)
            }
        }
    }

    // MARK: - Action pills

    /// Limit, Discharge, Top Up and Open, as one row of pills (AlDente-style):
    /// the things you reach for, each showing whether it is on.
    private var actionPills: some View {
        HStack(spacing: 6) {
            HStack(spacing: 3) {
                Text("Limit")
                    .foregroundStyle(.secondary)
                Text("\(viewModel.chargeLimitPercent)%")
                    .foregroundStyle(viewModel.chargeControlEnabled ? AnyShapeStyle(Brand.greenBright) : AnyShapeStyle(.secondary))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .scaledFont(.caption, weight: .semibold)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Color.primary.opacity(0.07), in: Capsule())

            Spacer(minLength: 0)

            if viewModel.supportsDischarge {
                Button {
                    viewModel.updateDischargeEnabled(!viewModel.dischargeEnabled)
                } label: {
                    pillLabel("Discharge", icon: "minus.circle")
                }
                .buttonStyle(PopoverPillStyle(isOn: viewModel.dischargeEnabled, tint: .orange))
                .disabled(!viewModel.chargeControlEnabled || viewModel.isDischargeDisabledByPolicy
                          || (!viewModel.dischargeEnabled && !viewModel.canStartDischarge))
                .help("Drain to the limit while plugged in")
            }

            Button {
                if viewModel.chargeOverride != nil {
                    viewModel.cancelChargeOverride()
                } else {
                    viewModel.startTopUp()
                }
            } label: {
                pillLabel("Top Up", icon: "plus.circle")
            }
            .buttonStyle(PopoverPillStyle(isOn: viewModel.chargeOverride != nil, tint: Brand.greenBright))
            .disabled(viewModel.chargeOverride == nil
                      && (!viewModel.chargeControlEnabled || viewModel.chargeLimitPercent >= 100
                          || !viewModel.isAdapterPluggedIn))
            .help("Charge to 100% once, back to your limit after unplugging")

            Button {
                (NSApp.delegate as? AppDelegate)?.showMainWindow()
            } label: {
                Image(systemName: "square.grid.2x2")
                    .scaledFont(.caption, weight: .semibold)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(PopoverPillStyle(isOn: false, tint: .primary, square: true))
            .help("Open Wattly")
            .accessibilityLabel("Open Wattly")
        }
    }

    private func pillLabel(_ title: LocalizedStringKey, icon: String) -> some View {
        HStack(spacing: 4) {
            Text(title)
            Image(systemName: icon)
        }
        .scaledFont(.caption, weight: .semibold)
        .lineLimit(1)
        .fixedSize()
    }

    // MARK: - Explanation card

    private struct Explanation {
        let icon: String
        let title: String
        let body: String
        let tint: Color
        var actionTitle: LocalizedStringKey? = nil
        var action: (() -> Void)? = nil
    }

    /// The one thing worth explaining right now, if anything: why the battery
    /// is where it is and what Wattly is doing about it.
    private var explanation: Explanation? {
        let pct = viewModel.batteryStatus?.currentPercent ?? 0
        let limit = viewModel.chargeLimitPercent

        if viewModel.controlState?.isHeatProtectionActive == true {
            let temp = viewModel.batteryStatus?.temperature ?? 0
            return Explanation(
                icon: "thermometer.sun.fill",
                title: String(localized: "Paused: the battery is warm"),
                body: String(format: String(localized: "The battery is at %.0f°C, above your %lld°C heat limit. Charging resumes once it cools down."),
                             temp, Int(viewModel.heatThresholdCelsius)),
                tint: .orange)
        }
        if let override = viewModel.chargeOverride {
            return Explanation(
                icon: "bolt.fill",
                title: String(localized: "Topping up to 100%"),
                body: override.mode == .untilUnplug
                    ? String(localized: "Charging to 100% once. It goes back to \(override.previousLimit)% after you unplug.")
                    : String(localized: "Charging to 100% once. \(override.remainingDescription)"),
                tint: Brand.greenBright)
        }
        if viewModel.controlState?.isDischarging == true {
            return Explanation(
                icon: "arrow.down.circle.fill",
                title: String(localized: "Draining back to \(limit)%"),
                body: String(localized: "The battery is at \(pct)%, above your \(limit)% limit. It stays plugged in, but the Mac runs on the battery until it reaches \(limit)%; then the adapter takes over again."),
                tint: .orange)
        }
        if viewModel.chargeControlEnabled, limit < 100, pct > limit {
            let why = String(localized: "The battery is at \(pct)%, above your \(limit)% limit. This happens when it charged while Wattly wasn't running, for example while the Mac was off. Charging stays paused, so it comes down as you use the Mac.")
            let hint = viewModel.supportsDischarge
                ? " " + String(localized: "Tap Discharge to bring it down now.")
                : ""
            return Explanation(icon: "info.circle.fill",
                               title: String(localized: "Above your limit"),
                               body: why + hint,
                               tint: .secondary)
        }
        if let state = viewModel.controlState, state.confidence == .degraded {
            let reason = state.reasons.first
            let text = [reason?.localizedDescription, reason?.suggestion].compactMap { $0 }.joined(separator: " ")
            return Explanation(
                icon: "exclamationmark.triangle.fill",
                title: String(localized: "macOS may be overriding charge control"),
                body: text.isEmpty ? state.statusDescription : text,
                tint: .yellow,
                actionTitle: "Check",
                action: { viewModel.runOverrideDetection() })
        }
        return nil
    }

    private func explanationCard(_ e: Explanation) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: e.icon)
                .scaledFont(.title3)
                .foregroundStyle(e.tint == .secondary ? AnyShapeStyle(.secondary) : AnyShapeStyle(e.tint))
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(e.title)
                        .scaledFont(.callout, weight: .semibold)
                    Spacer(minLength: 4)
                    if let title = e.actionTitle, let action = e.action {
                        Button(title, action: action)
                            .buttonStyle(.capsuleSmall)
                    }
                }
                Text(e.body)
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
        .transition(.opacity)
    }

    // MARK: - Limit slider

    private var limitSlider: some View {
        VStack(alignment: .leading, spacing: 6) {
            StyledSlider(
                value: Binding(
                    get: { Double(viewModel.chargeLimitPercent) },
                    set: { viewModel.updateChargeLimit(Int($0)) }
                ),
                range: 20...100,
                step: 5,
                tint: Brand.accent,
                disabled: !viewModel.experimentalEnabled,
                suffix: "%",
                showsValue: false
            )
            if explanation == nil, let line = quietStatus {
                Text(localized: line.text)
                    .scaledFont(.caption)
                    .foregroundStyle(line.tint == .secondary ? AnyShapeStyle(.secondary) : AnyShapeStyle(line.tint))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// One quiet line under the slider when nothing needs a card.
    private var quietStatus: (text: String, tint: Color)? {
        if !viewModel.experimentalEnabled {
            return (String(localized: "Enable charge control in Settings."), .secondary)
        }
        if !viewModel.chargeControlEnabled {
            return (String(localized: "Helper not connected — install in Settings."), .red)
        }
        if let schedule = viewModel.activeSchedule {
            return (schedule.name, Brand.accent)
        }
        return viewModel.controlState.map { ($0.statusDescription, .secondary) }
    }

    // MARK: - Mode card

    private var modeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            PillSegmentedPicker(
                selection: Binding(
                    get: { viewModel.currentMode },
                    set: { mode in withAnimation(.snappy(duration: 0.22)) { viewModel.setMode(mode) } }
                ),
                options: modeOptions,
                label: { $0.displayName }
            )
            .frame(maxWidth: .infinity)

            let actions = quickActionItems
            if !actions.isEmpty {
                HStack(spacing: 6) {
                    ForEach(actions, id: \.label) { item in
                        Button(action: item.action) {
                            Label { Text(localized: item.label) } icon: { Image(systemName: item.icon) }
                                .labelStyle(TightLabelStyle())
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .buttonStyle(.capsuleSmall)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// The three presets, plus Custom while the settings match none of them,
    /// so something is always shown as selected.
    private var modeOptions: [WattlyMode] {
        viewModel.currentMode == .custom
            ? WattlyMode.selectableModes + [.custom]
            : WattlyMode.selectableModes
    }

    private struct QuickAction {
        let icon: String
        let label: String
        let action: () -> Void
    }

    /// One-tap actions that apply right now (each hides when it doesn't).
    private var quickActionItems: [QuickAction] {
        var items: [QuickAction] = []
        // Top Up is a pill above; offer "Full now" only when that pill can't.
        if !viewModel.chargeControlEnabled, viewModel.canChargeToFullNow {
            items.append(QuickAction(icon: "bolt.fill", label: "Full now") { viewModel.chargeToFullNow() })
        }
        if viewModel.canChargeByMorning {
            items.append(QuickAction(icon: "sunrise.fill", label: "By morning") { viewModel.chargeByTomorrowMorning() })
        }
        if viewModel.canPauseTonight {
            items.append(QuickAction(icon: "moon.fill", label: "Pause tonight") { viewModel.pauseChargingTonight() })
        }
        return items
    }

    // MARK: - Stats

    private var statsContent: some View {
        VStack(spacing: 8) {
            statRow(icon: "heart.fill", label: "Health",
                    value: viewModel.batteryStatus.map { String(format: "%.1f%%", $0.healthPercent) } ?? "–",
                    detail: viewModel.batteryStatus.map { "\($0.maxCapacity) / \($0.designCapacity) mAh" })

            if let status = viewModel.batteryStatus, let raw = status.rawPercent {
                statRow(icon: "percent", label: "Battery",
                        value: "\(status.currentPercent)%",
                        detail: "HW: \(raw)%")
            }

            statRow(icon: "arrow.triangle.2.circlepath", label: "Cycle Count",
                    value: viewModel.batteryStatus.map { "\($0.cycleCount)" } ?? "–",
                    detail: "of ~1000 recommended")

            if let temp = viewModel.batteryStatus?.temperature, temp > 0 {
                statRow(icon: "thermometer.medium", label: "Temperature",
                        value: String(format: "%.1f°C", temp),
                        color: temperatureColor(temp))
            }

            if let status = viewModel.batteryStatus, abs(status.amperage) > 0 {
                let watts = status.voltage * abs(status.amperage) / 1000.0
                statRow(icon: "bolt.circle", label: "Power",
                        value: String(format: "%.1f W", watts),
                        detail: String(format: "%.2fV / %.0f mA", status.voltage, status.amperage))
            }

            if let ttf = viewModel.batteryStatus?.timeToFull, ttf > 0 {
                statRow(icon: "clock.fill", label: "Time to Full", value: formatMinutes(ttf))
            }
            if let tte = viewModel.batteryStatus?.timeToEmpty, tte > 0 {
                statRow(icon: "clock", label: "Remaining", value: formatMinutes(tte))
            }

            if viewModel.showPowerFlow, let status = viewModel.batteryStatus {
                PowerFlowView(data: viewModel.powerFlow ?? PowerFlowData.from(status))
                    .padding(.top, 4)
            }

            if let stress = viewModel.todayStressScore, stress.score > 0 {
                Divider()
                stressScoreRow(stress)
            }

            // Back to controls
            HStack {
                Text("Activity")
                    .scaledFont(.caption, weight: .medium)
                    .foregroundStyle(.secondary)
                Spacer()

                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        showTimeline.toggle()
                    }
                } label: {
                    Image(systemName: showTimeline ? "clock.fill" : "clock")
                        .scaledFont(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(showTimeline ? Brand.accent : .secondary)
            }

            if showTimeline {
                CompactTimelineView(events: viewModel.recentTimelineEvents)
            }
        }
    }

    private func stressScoreRow(_ stress: DailyStressScore) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: "gauge.with.dots.needle.33percent")
                    .scaledFont(.caption)
                    .foregroundStyle(stressColor(stress.level))
                    .frame(width: 16)
                Text("Battery Stress")
                    .scaledFont(.subheadline)
                Spacer()
                Text(localized: stress.level.displayName)
                    .scaledFont(.subheadline, weight: .medium)
                    .foregroundStyle(stressColor(stress.level))
            }

            HStack(spacing: 12) {
                Text(String(format: "%.0fh >90%%", stress.hoursAbove90))
                Text(String(format: "%.0f°C avg", stress.avgChargingTemp))
                Text(String(format: "%.1f cycles", stress.cyclesFraction))
            }
            .scaledFont(size: 9, monospacedDigit: true)
            .foregroundStyle(.tertiary)

            if let suggestion = stress.suggestion {
                HStack(spacing: 4) {
                    Image(systemName: "lightbulb.fill")
                        .scaledFont(size: 9)
                        .foregroundStyle(.yellow)
                    Text(localized: suggestion)
                        .scaledFont(size: 9)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
    }

    private func statRow(icon: String, label: String, value: String,
                         detail: String? = nil, color: Color? = nil) -> some View {
        HStack {
            Image(systemName: icon)
                .scaledFont(.caption)
                .foregroundStyle(color ?? .secondary)
                .frame(width: 16)
            Text(localized: label)
                .scaledFont(.subheadline)
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text(value)
                    .scaledFont(.subheadline, weight: .medium, monospacedDigit: true)
                    .foregroundStyle(color ?? .primary)
                if let detail {
                    Text(localized: detail)
                        .scaledFont(size: 10)
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    // MARK: - Footer

    private var footerSection: some View {
        HStack {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { showStats.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: showStats ? "slider.horizontal.3" : "chart.bar.xaxis")
                        .scaledFont(.caption)
                    Text(showStats ? "Controls" : "Stats")
                        .scaledFont(.caption)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(showStats ? AnyShapeStyle(Brand.greenBright) : AnyShapeStyle(.secondary))

            Spacer()

            Button {
                viewModel.onQuit()
                NSApp.terminate(nil)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "power")
                        .scaledFont(.caption)
                    Text("Quit")
                        .scaledFont(.caption)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 2)
    }

    // MARK: - Helpers

    /// A few words; the card below carries the explanation.
    private var statusHeadline: String {
        if viewModel.controlState?.isHeatProtectionActive == true { return "Paused: too warm" }
        if viewModel.controlState?.isDischarging == true { return "Draining to limit" }
        if viewModel.chargeOverride != nil { return "Topping up" }
        if viewModel.batteryStatus?.isCharging == true { return "Charging" }
        if viewModel.batteryStatus?.isACConnected == true { return "On adapter" }
        return "On battery"
    }

    private func healthColor(_ percent: Double) -> Color {
        BatteryColors.health(percent)
    }

    private func temperatureColor(_ temp: Double) -> Color {
        BatteryColors.temperature(temp)
    }

    private func stressColor(_ level: StressLevel) -> Color {
        BatteryColors.stress(level)
    }

    private func formatMinutes(_ minutes: Int) -> String {
        BatteryFormat.minutes(minutes)
    }
}


/// Icon and title with a small gap, so three one-tap actions fit in one row.
private struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}


/// Capsule pill for the popover's action row: outlined when off, tinted when on.
private struct PopoverPillStyle: ButtonStyle {
    let isOn: Bool
    let tint: Color
    var square = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isOn ? AnyShapeStyle(tint) : AnyShapeStyle(.primary))
            .padding(.horizontal, square ? 0 : 10)
            .frame(height: 28)
            .background(
                Capsule().fill(isOn ? tint.opacity(0.18) : Color.primary.opacity(configuration.isPressed ? 0.14 : 0.07))
            )
            .overlay(Capsule().strokeBorder(isOn ? tint.opacity(0.45) : Color.primary.opacity(0.10), lineWidth: 1))
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Capsule())
    }
}
