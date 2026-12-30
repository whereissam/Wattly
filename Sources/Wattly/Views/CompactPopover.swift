import SwiftUI
import WattlyKit

/// Menu bar popover. A calm layout: the number, one status line, one card for the
/// limit, one for mode and one-tap actions, and a footer. Graphite page
/// background so it matches the main window, not the wallpaper.
struct CompactPopover: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var showStats = false
    @State private var showTimeline = false
    @State private var showWarnings = false

    var body: some View {
        VStack(spacing: 14) {
            bannerStack
            headerSection

            hairline
            if showStats {
                statsContent
            } else {
                limitCard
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
        .background(PageBackground().ignoresSafeArea())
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

        if viewModel.controlState?.isHeatProtectionActive == true {
            banner(icon: "thermometer.sun.fill", text: "Heat protection active — charging paused", tint: .red)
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

    // MARK: - Limit card

    private var limitCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Charge Limit")
                    .scaledFont(.callout, weight: .medium)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(viewModel.chargeLimitPercent)%")
                    .scaledFont(size: 22, weight: .semibold, design: .rounded, monospacedDigit: true)
                    .foregroundStyle(viewModel.experimentalEnabled ? AnyShapeStyle(Brand.greenBright) : AnyShapeStyle(.secondary))
                    .contentTransition(.numericText())
            }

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

            HStack(spacing: 8) {
                condensedStatus
                if viewModel.chargeControlEnabled && viewModel.supportsDischarge
                    && viewModel.controlState?.isDischarging != true
                    && viewModel.chargeOverride == nil {
                    Button {
                        viewModel.updateDischargeEnabled(true)
                    } label: {
                        Label("Discharge", systemImage: "arrow.down")
                            .labelStyle(TightLabelStyle())
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .buttonStyle(.capsuleSmall)
                    .disabled(!viewModel.canStartDischarge)
                    .help("Drain back to the limit while plugged in")
                }
            }

            if shouldOfferWarningDetails {
                warningToggleRow
            }
            if showWarnings {
                reasonDisplay
            }
        }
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
        if viewModel.chargeControlEnabled, viewModel.chargeLimitPercent < 100,
           viewModel.batteryStatus?.isACConnected == true, viewModel.chargeOverride == nil {
            items.append(QuickAction(icon: "bolt.fill", label: "Top Up") { viewModel.startTopUp() })
        } else if viewModel.canChargeToFullNow {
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

    // MARK: - Condensed Status

    @ViewBuilder
    private var condensedStatus: some View {
        if let override = viewModel.chargeOverride {
            HStack {
                Text(override.mode == .untilUnplug
                     ? "Charging to 100% — reverts on unplug"
                     : "Charging to 100%")
                    .scaledFont(.caption)
                    .foregroundStyle(Brand.accent)
                Spacer()
                Button("Cancel") {
                    viewModel.cancelChargeOverride()
                }
                .buttonStyle(.capsuleSmall)
                .foregroundStyle(Brand.accent)
            }
        } else if let state = viewModel.controlState, state.isDischarging {
            HStack {
                Text("\(viewModel.batteryStatus?.currentPercent ?? 0)% → \(state.limitPercent)%")
                    .scaledFont(.caption, monospacedDigit: true)
                    .foregroundStyle(.orange)
                Spacer()
                Button("Cancel") {
                    viewModel.updateDischargeEnabled(false)
                }
                .buttonStyle(.capsuleSmall)
                .foregroundStyle(.orange)
            }
        } else if let schedule = viewModel.activeSchedule {
            HStack(spacing: 4) {
                Image(systemName: "calendar.badge.clock")
                    .scaledFont(.caption)
                    .foregroundStyle(Brand.accent)
                Text(schedule.name)
                    .scaledFont(.caption)
                    .foregroundStyle(Brand.accent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if viewModel.controlState?.confidence == .degraded {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .scaledFont(.caption)
                    .foregroundStyle(.yellow)
                Text("macOS may be overriding charge control")
                    .scaledFont(.caption)
                    .foregroundStyle(.yellow)
                Spacer()
                Button("Check") {
                    viewModel.runOverrideDetection()
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showWarnings = true
                    }
                }
                .buttonStyle(.capsuleSmall)
                .foregroundStyle(.yellow)
            }
        } else if viewModel.chargeControlEnabled, let state = viewModel.controlState {
            HStack(spacing: 4) {
                Text(localized: state.statusDescription)
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if !viewModel.experimentalEnabled {
            HStack(spacing: 4) {
                Image(systemName: "info.circle")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
                Text("Enable charge control in Settings.")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 4) {
                Image(systemName: "exclamationmark.circle")
                    .scaledFont(.caption)
                    .foregroundStyle(.red)
                Text("Helper not connected — install in Settings.")
                    .scaledFont(.caption)
                    .foregroundStyle(.red)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Warning Details

    @ViewBuilder
    private var reasonDisplay: some View {
        if let reasons = viewModel.controlState?.reasons, !reasons.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(reasons.prefix(3).enumerated()), id: \.offset) { _, reason in
                    HStack(spacing: 4) {
                        Text("•")
                            .scaledFont(.caption)
                            .foregroundStyle(.tertiary)
                        Text(reason.localizedDescription)
                            .scaledFont(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                if let suggestion = reasons.first(where: { $0.suggestion != nil })?.suggestion {
                    HStack(spacing: 4) {
                        Image(systemName: "lightbulb.fill")
                            .scaledFont(.caption)
                            .foregroundStyle(.yellow)
                        Text(localized: suggestion)
                            .scaledFont(.caption)
                            .foregroundStyle(.yellow)
                    }
                    .padding(.top, 1)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var warningToggleRow: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                showWarnings.toggle()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: showWarnings ? "chevron.down.circle"
                      : (viewModel.controlState?.confidence == .degraded ? "exclamationmark.triangle.fill" : "info.circle"))
                    .scaledFont(.caption)
                    .foregroundStyle(viewModel.controlState?.confidence == .degraded ? .yellow : .secondary)
                Text(showWarnings ? "Hide details" : "Show details")
                    .scaledFont(.caption, weight: .medium)
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .buttonStyle(.plain)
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
                (NSApp.delegate as? AppDelegate)?.showMainWindow()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "macwindow")
                        .scaledFont(.caption)
                    Text("Open Wattly")
                        .scaledFont(.caption)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)

            Spacer()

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

    private var statusHeadline: String {
        if viewModel.controlState?.isHeatProtectionActive == true {
            return "Charging paused for temperature protection"
        }
        if viewModel.controlState?.isDischarging == true {
            return "Battery is draining back to your limit"
        }
        if viewModel.chargeOverride != nil {
            return "Temporary override is active"
        }
        if viewModel.batteryStatus?.isCharging == true {
            return "Charging is active"
        }
        if viewModel.batteryStatus?.isACConnected == true {
            return "Adapter power is covering current load"
        }
        return "Running on battery power"
    }

    private var shouldOfferWarningDetails: Bool {
        // Only when something needs explaining; the status line covers the normal case.
        guard viewModel.controlState?.confidence == .degraded,
              let reasons = viewModel.controlState?.reasons else { return false }
        return !reasons.isEmpty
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
