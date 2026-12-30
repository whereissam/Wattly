import SwiftUI
import WattlyKit

/// Menu bar popover. A calm layout: the number, one status line, one card for the
/// limit, one for mode and one-tap actions, and a footer. No background of
/// its own: the popover's material shows edge to edge, arrow included.
struct CompactPopover: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var showStats = false
    @State private var showTimeline = false
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 14) {
            bannerStack
            headerSection

            if showStats {
                hairline
                statsContent
            } else {
                batteryBar
                if let explanation {
                    explanationCard(explanation)
                } else if let line = quietStatus {
                    Text(localized: line.text)
                        .scaledFont(.caption)
                        .foregroundStyle(line.tint == .secondary ? AnyShapeStyle(.secondary) : AnyShapeStyle(line.tint))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                actionBar
                if viewModel.experimentalEnabled {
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
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(viewModel.batteryStatus?.currentPercent ?? 0)%")
                    .scaledFont(size: 30, weight: .semibold, design: .rounded, monospacedDigit: true)
                    .contentTransition(.numericText())

                HStack(spacing: 6) {
                    Circle()
                        .fill(statusTint)
                        .frame(width: 6, height: 6)
                    Text(localized: statusHeadline)
                        .scaledFont(.caption, weight: .medium)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if viewModel.showHardwarePercent,
                       let raw = viewModel.batteryStatus?.rawPercent,
                       raw != viewModel.batteryStatus?.currentPercent {
                        Text("· HW \(raw)%")
                            .scaledFont(.caption, monospacedDigit: true)
                            .foregroundStyle(.tertiary)
                            .help("Raw battery gauge reading; macOS shows a smoothed value")
                    }
                }
            }

            Spacer(minLength: 0)

            // Labelled, not a ring: a bare "89" next to the charge read as charge.
            if let status = viewModel.batteryStatus {
                HStack(spacing: 4) {
                    Image(systemName: "heart.fill")
                        .scaledFont(.caption2)
                        .foregroundStyle(status.healthPercent >= 80 ? Brand.greenBright : healthColor(status.healthPercent))
                    Text("Health \(Int(status.healthPercent.rounded()))%")
                        .scaledFont(.caption, weight: .semibold, monospacedDigit: true)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Color.primary.opacity(0.07), in: Capsule())
                .help("Battery health: how much charge it holds compared with new")
            }
        }
    }

    private var statusTint: Color {
        if viewModel.controlState?.isHeatProtectionActive == true { return .orange }
        if viewModel.controlState?.isDischarging == true || isDraining { return .orange }
        if viewModel.chargeOverride != nil || viewModel.batteryStatus?.isCharging == true { return Brand.greenBright }
        return Color.primary.opacity(0.35)
    }

    /// Discharge on and above the limit: draining (or about to, right after a relaunch).
    private var isDraining: Bool {
        let pct = viewModel.batteryStatus?.currentPercent ?? 0
        return viewModel.controlState?.isDischarging == true
            || (viewModel.dischargeEnabled && viewModel.chargeControlEnabled && pct > viewModel.chargeLimitPercent)
    }

    // MARK: - Battery bar

    /// The battery and the limit in one control: the fill is the charge, the
    /// white marker is the limit (drag it), and charge above the limit shows orange.
    private var batteryBar: some View {
        LimitBatteryBar(
            percent: viewModel.batteryStatus?.currentPercent ?? 0,
            limit: viewModel.chargeLimitPercent,
            enabled: viewModel.experimentalEnabled,
            onChange: { viewModel.updateChargeLimit($0) }
        )
    }

    // MARK: - Actions

    /// Discharge and Top Up as one grouped control, with the timed actions in a menu.
    private var actionBar: some View {
        HStack(spacing: 0) {
            if viewModel.supportsDischarge {
                Button {
                    viewModel.updateDischargeEnabled(!viewModel.dischargeEnabled)
                } label: {
                    Label("Discharge", systemImage: "arrow.down")
                        .labelStyle(TightLabelStyle())
                }
                .buttonStyle(SegmentStyle(isOn: viewModel.dischargeEnabled, tint: .orange))
                .disabled(!viewModel.chargeControlEnabled || viewModel.isDischargeDisabledByPolicy
                          || (!viewModel.dischargeEnabled && !viewModel.canStartDischarge))
                .help("Drain to the limit while plugged in")

                segmentDivider
            }

            Button {
                if viewModel.chargeOverride != nil {
                    viewModel.cancelChargeOverride()
                } else {
                    viewModel.startTopUp()
                }
            } label: {
                Label("Top Up", systemImage: "bolt.fill")
                    .labelStyle(TightLabelStyle())
            }
            .buttonStyle(SegmentStyle(isOn: viewModel.chargeOverride != nil, tint: Brand.greenBright))
            .disabled(viewModel.chargeOverride == nil
                      && (!viewModel.chargeControlEnabled || viewModel.chargeLimitPercent >= 100
                          || !viewModel.isAdapterPluggedIn))
            .help("Charge to 100% once, back to your limit after unplugging")

            let actions = quickActionItems
            if !actions.isEmpty {
                segmentDivider
                Menu {
                    ForEach(actions, id: \.label) { item in
                        Button(action: item.action) {
                            Label { Text(localized: item.label) } icon: { Image(systemName: item.icon) }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .scaledFont(.callout, weight: .semibold)
                        .frame(width: 40)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize(horizontal: true, vertical: false)
                .help("More actions")
            }
        }
        .frame(height: 34)
        .background(Color.primary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private var segmentDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.10))
            .frame(width: 1)
            .padding(.vertical, 8)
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
                body: String(format: String(localized: "%.0f°C, above your %lld°C limit. Charging resumes when it cools."),
                             temp, Int(viewModel.heatThresholdCelsius)),
                tint: .orange)
        }
        if let override = viewModel.chargeOverride {
            return Explanation(
                icon: "bolt.fill",
                title: String(localized: "Topping up to 100%"),
                body: override.readyBy.map {
                        String(localized: "Learned: full by \($0.formatted(date: .omitted, time: .shortened)), when you usually unplug. Back to \(override.previousLimit)% after.")
                    } ?? (override.mode == .untilUnplug
                    ? String(localized: "Back to \(override.previousLimit)% after you unplug.")
                    : override.remainingDescription),
                tint: Brand.greenBright)
        }
        if isDraining {
            return Explanation(
                icon: "arrow.down.circle.fill",
                title: String(localized: "Draining to \(limit)%"),
                body: String(localized: "Plugged in, but running on the battery until \(limit)%. Then the adapter takes over."),
                tint: .orange)
        }
        if viewModel.chargeControlEnabled, limit < 100, pct > limit {
            return Explanation(
                icon: "info.circle.fill",
                title: String(localized: "Above your limit"),
                body: viewModel.supportsDischarge
                    ? String(localized: "Probably charged while Wattly wasn't running. Charging is paused; Discharge brings it down now.")
                    : String(localized: "Probably charged while Wattly wasn't running. Charging is paused, so it comes down as you use the Mac."),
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
                .scaledFont(.callout, weight: .semibold)
                .foregroundStyle(e.tint == .secondary ? AnyShapeStyle(.secondary) : AnyShapeStyle(e.tint))
                .frame(width: 18)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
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
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .transition(.opacity)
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
        PillSegmentedPicker(
            selection: Binding(
                get: { viewModel.currentMode },
                set: { mode in withAnimation(.snappy(duration: 0.22)) { viewModel.setMode(mode) } }
            ),
            options: modeOptions,
            label: { $0.displayName }
        )
        .frame(maxWidth: .infinity)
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
        VStack(spacing: 12) {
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
                    detail: "of ~1000")

            if let temp = viewModel.batteryStatus?.temperature, temp > 0 {
                statRow(icon: "thermometer.medium", label: "Temperature",
                        value: String(format: "%.1f°C", temp),
                        color: temp >= 35 ? temperatureColor(temp) : nil)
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
            // Same shape as the rows above: icon, label, control on the right.
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    showTimeline.toggle()
                }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                        .scaledFont(.caption, weight: .medium)
                        .foregroundStyle(.secondary)
                        .frame(width: 18)
                    Text("Activity")
                        .scaledFont(.subheadline)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .scaledFont(.caption2, weight: .semibold)
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(showTimeline ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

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
        // Icon, label and value share the first baseline; the detail sits
        // under the value. Icons are all the same quiet glyph; colour only
        // on the value, and only when it means something.
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon)
                .scaledFont(.caption, weight: .medium)
                .foregroundStyle(.secondary)
                .frame(width: 18)
            Text(localized: label)
                .scaledFont(.subheadline)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(value)
                    .scaledFont(.subheadline, weight: .semibold, monospacedDigit: true)
                    .foregroundStyle(color ?? .primary)
                if let detail {
                    Text(localized: detail)
                        .scaledFont(.caption2, monospacedDigit: true)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Footer

    private var footerSection: some View {
        HStack {
            Button {
                openMainWindow()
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

            iconMenu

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

    /// Pick the menu bar icon from here; the button shows the current one.
    private var iconMenu: some View {
        let current = viewModel.resolvedIconStyle
        return Menu {
            ForEach(MenuBarIconStyle.allCases) { style in
                Button {
                    viewModel.menuBarIconStyle = style.rawValue
                } label: {
                    if let glyph = iconPreview(style) {
                        Label { Text(localized: style.rawValue) } icon: { Image(nsImage: glyph) }
                    } else {
                        Text(localized: style.rawValue)
                    }
                }
                .disabled(style == current)
            }
        } label: {
            HStack(spacing: 4) {
                if let glyph = iconPreview(current) {
                    Image(nsImage: glyph).renderingMode(.template)
                }
                Text("Icon")
                    .scaledFont(.caption)
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(.secondary)
        .help("Menu bar icon")
    }

    private func iconPreview(_ style: MenuBarIconStyle) -> NSImage? {
        let image = MenuBarGlyph.image(
            style: style,
            percent: viewModel.batteryStatus?.currentPercent ?? 80,
            limit: viewModel.chargeControlEnabled ? viewModel.chargeLimitPercent : nil,
            isCharging: false, heatActive: false)
        image?.isTemplate = true
        return image
    }

    /// Bring the window back, or open a new one if it was closed.
    private func openMainWindow() {
        if (NSApp.delegate as? AppDelegate)?.showMainWindow() != true {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    // MARK: - Helpers

    /// A few words; the card below carries the explanation.
    private var statusHeadline: String {
        if viewModel.controlState?.isHeatProtectionActive == true { return "Paused: too warm" }
        if isDraining { return "Draining to limit" }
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


/// One segment of the grouped action control: plain when off, tinted when on.
private struct SegmentStyle: ButtonStyle {
    let isOn: Bool
    let tint: Color
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaledFont(.caption, weight: .semibold)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(isOn ? AnyShapeStyle(tint) : AnyShapeStyle(.primary))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(isOn ? tint.opacity(0.18) : Color.primary.opacity(configuration.isPressed ? 0.08 : 0))
            .opacity(isEnabled ? 1 : 0.38)
            .contentShape(Rectangle())
    }
}

/// The battery as a bar with the charge limit on it. Drag anywhere to move
/// the limit (5% steps, 20–100%); arrow keys / VoiceOver adjust it too.
private struct LimitBatteryBar: View {
    let percent: Int
    let limit: Int
    let enabled: Bool
    let onChange: (Int) -> Void
    @State private var dragLimit: Int?

    private let trackHeight: CGFloat = 26
    private let labelHeight: CGFloat = 18

    var body: some View {
        let shown = dragLimit ?? limit
        GeometryReader { geo in
            let w = geo.size.width
            let x: (Int) -> CGFloat = { w * CGFloat(min(max($0, 0), 100)) / 100 }
            let fillWidth = x(percent)
            let withinLimit = x(min(percent, shown))

            ZStack(alignment: .topLeading) {
                // Track with the charge fill; charge above the limit in orange.
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.08))
                    .overlay(alignment: .leading) {
                        HStack(spacing: 0) {
                            LinearGradient(colors: [Brand.accent, Brand.greenBright],
                                           startPoint: .leading, endPoint: .trailing)
                                .frame(width: withinLimit)
                            if enabled && percent > shown {
                                Color.orange.opacity(0.8)
                                    .frame(width: max(0, fillWidth - withinLimit))
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .frame(height: trackHeight)
                    .offset(y: labelHeight)

                if enabled {
                    // Limit marker and its label.
                    Capsule()
                        .fill(.white)
                        .frame(width: 4, height: trackHeight + 8)
                        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                        .position(x: min(max(x(shown), 2), w - 2), y: labelHeight + trackHeight / 2)
                    Text("Limit \(shown)%")
                        .scaledFont(.caption2, weight: .semibold, monospacedDigit: true)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .position(x: min(max(x(shown), 34), w - 34), y: labelHeight / 2 - 2)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard enabled, w > 0 else { return }
                        let raw = Double(value.location.x / w) * 100
                        dragLimit = min(100, max(20, Int((raw / 5).rounded()) * 5))
                    }
                    .onEnded { _ in
                        if let d = dragLimit, d != limit { onChange(d) }
                        dragLimit = nil
                    }
            )
        }
        .frame(height: labelHeight + trackHeight + 4)
        .animation(.snappy(duration: 0.2), value: percent)
        .accessibilityElement()
        .accessibilityLabel("Charge Limit")
        .accessibilityValue("\(shown)%, battery \(percent)%")
        .accessibilityAdjustableAction { direction in
            guard enabled else { return }
            switch direction {
            case .increment: onChange(min(100, limit + 5))
            case .decrement: onChange(max(20, limit - 5))
            @unknown default: break
            }
        }
    }
}
