import SwiftUI
import AidenteKit

/// Menu bar popover with full battery status, controls, and quick actions.
struct CompactPopover: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var showStats = false
    @State private var showTimeline = false

    var body: some View {
        VStack(spacing: 0) {
            // Managed policy banner
            if viewModel.managedPolicy.isManaged {
                managedPolicyBanner
            }

            // Session conflict banner
            if viewModel.hasSessionConflict {
                sessionConflictBanner
            }

            // Heat protection banner
            if viewModel.controlState?.isHeatProtectionActive == true {
                heatProtectionBanner
            }

            // Calibration progress indicator
            if viewModel.isCalibrating, let calState = viewModel.calibrationState {
                calibrationBanner(calState)
            }

            // Header: battery percentage + health ring
            headerSection

            // Mode selector
            if viewModel.experimentalEnabled {
                modeSelector
                quickActions
            }

            Divider()

            mainSection

            Divider()

            footerSection
        }
        .padding(.vertical, 8)
    }

    // MARK: - Heat Protection Banner

    private var heatProtectionBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "thermometer.sun.fill")
                .foregroundStyle(.red)
            Text("Heat protection active — charging paused")
                .scaledFont(.caption)
                .foregroundStyle(.red)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.red.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 8)
    }

    // MARK: - Calibration Banner

    private func calibrationBanner(_ state: CalibrationController.CalibrationState) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(.orange)
                Text(state.phaseDescription)
                    .scaledFont(.caption, weight: .medium)
                    .foregroundStyle(.orange)
            }
            ProgressView(value: state.progress)
                .tint(.orange)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 8)
    }

    // MARK: - Managed Policy Banner

    private var managedPolicyBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.fill")
                .foregroundStyle(.secondary)
            Text("Managed by your organization")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.gray.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 8)
    }

    // MARK: - Session Conflict Banner

    private var sessionConflictBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "person.2.fill")
                .foregroundStyle(.purple)
            Text("Another session is controlling charging")
                .scaledFont(.caption)
                .foregroundStyle(.purple)
            Spacer()
            Button {
                viewModel.takeSessionControl()
            } label: {
                Text("Take Control")
                    .scaledFont(.caption2)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.purple)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.purple.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 8)
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(viewModel.batteryStatus?.currentPercent ?? 0)%")
                        .scaledFont(size: 40, weight: .medium, design: .rounded)
                        .monospacedDigit()

                    if viewModel.showHardwarePercent,
                       let raw = viewModel.batteryStatus?.rawPercent,
                       raw != viewModel.batteryStatus?.currentPercent {
                        Text("HW: \(raw)%")
                            .scaledFont(size: 13, weight: .medium, design: .rounded)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 4) {
                    Image(systemName: viewModel.batteryStatus?.isACConnected == true
                          ? "powerplug.fill" : "battery.100percent")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)

                    Text(viewModel.batteryStatus?.powerSourceDescription ?? "Unknown")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)

                    if viewModel.controlState?.isDischarging == true {
                        Text("Discharging")
                            .scaledFont(.caption)
                            .foregroundStyle(.orange)
                    } else if viewModel.batteryStatus?.isCharging == true {
                        Text("Charging")
                            .scaledFont(.caption)
                            .foregroundStyle(.green)
                    }

                    Spacer()

                    // Trust badge
                    trustBadge
                }
            }

            Spacer()

            // Health ring
            if let status = viewModel.batteryStatus {
                VStack(spacing: 2) {
                    ZStack {
                        Circle()
                            .stroke(.quaternary, lineWidth: 4)
                        Circle()
                            .trim(from: 0, to: status.healthPercent / 100.0)
                            .stroke(healthColor(status.healthPercent), lineWidth: 4)
                            .rotationEffect(.degrees(-90))
                        Text("\(Int(status.healthPercent))%")
                            .scaledFont(size: 11, weight: .medium)
                    }
                    .frame(width: 50, height: 50)

                    if let delta = BatteryHistory.shared.healthDelta(days: 30) {
                        Text(String(format: "%+.1f%%/30d", delta))
                            .scaledFont(size: 9)
                            .foregroundStyle(delta < 0 ? .red : .green)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: - Main Section

    private var mainSection: some View {
        VStack(spacing: 12) {
            if showStats {
                statsContent
            } else {
                controlContent
            }
            toolbarRow
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: - Controls

    private var controlContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Charge limit label
            HStack {
                Text("Charge Limit")
                    .scaledFont(.subheadline, weight: .medium)

                Spacer()

                if viewModel.experimentalEnabled {
                    Text("Experimental")
                        .scaledFont(size: 9, weight: .medium)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.orange.opacity(0.2))
                        .foregroundStyle(.orange)
                        .clipShape(Capsule())
                }
            }

            // Styled slider with editable value field
            StyledSlider(
                value: Binding(
                    get: { Double(viewModel.chargeLimitPercent) },
                    set: { viewModel.updateChargeLimit(Int($0)) }
                ),
                range: 20...100,
                step: 5,
                tint: .blue,
                disabled: !viewModel.experimentalEnabled,
                suffix: "%"
            )

            // Condensed status (single most important line)
            condensedStatus

            // Reason explanation (why is this happening?)
            reasonDisplay

            // Compact activity timeline
            if showTimeline {
                CompactTimelineView(events: viewModel.recentTimelineEvents)
            }
        }
    }

    // MARK: - Quick Actions

    @ViewBuilder
    private var quickActions: some View {
        let hasAny = viewModel.canChargeByMorning || viewModel.canPauseTonight || viewModel.canChargeToFullNow
        if hasAny {
            HStack(spacing: 6) {
                if viewModel.canChargeToFullNow {
                    quickActionButton(
                        icon: "bolt.fill",
                        label: "Full now",
                        color: .blue
                    ) {
                        viewModel.chargeToFullNow()
                    }
                }
                if viewModel.canChargeByMorning {
                    quickActionButton(
                        icon: "sunrise.fill",
                        label: "By morning",
                        color: .orange
                    ) {
                        viewModel.chargeByTomorrowMorning()
                    }
                }
                if viewModel.canPauseTonight {
                    quickActionButton(
                        icon: "moon.fill",
                        label: "Pause tonight",
                        color: .indigo
                    ) {
                        viewModel.pauseChargingTonight()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
    }

    private func quickActionButton(icon: String, label: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .scaledFont(size: 9)
                Text(label)
                    .scaledFont(size: 9, weight: .medium)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            .background(color.opacity(0.1))
            .foregroundStyle(color)
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Mode Selector

    private var modeSelector: some View {
        HStack(spacing: 4) {
            ForEach(AidenteMode.selectableModes, id: \.rawValue) { mode in
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        viewModel.setMode(mode)
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: mode.iconName)
                            .scaledFont(size: 9)
                        Text(mode.displayName)
                            .scaledFont(size: 10, weight: .medium)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity)
                    .background(viewModel.currentMode == mode
                        ? modeColor(mode).opacity(0.15)
                        : Color.clear)
                    .foregroundStyle(viewModel.currentMode == mode
                        ? modeColor(mode)
                        : .secondary)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .overlay(alignment: .trailing) {
            if viewModel.currentMode == .custom {
                Text("Custom")
                    .scaledFont(size: 8, weight: .medium)
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 20)
            }
        }
    }

    private func modeColor(_ mode: AidenteMode) -> Color {
        switch mode {
        case .protect: return .green
        case .travel: return .blue
        case .fullPower: return .orange
        case .custom: return .secondary
        }
    }

    // MARK: - Trust Badge

    private var trustBadge: some View {
        Group {
            if !viewModel.chargeControlEnabled {
                trustPill(icon: "circle", color: .secondary, text: "Read-only")
            } else if viewModel.controlState?.confidence == .degraded {
                trustPill(icon: "exclamationmark.triangle.fill", color: .yellow, text: "Override")
            } else if viewModel.controlState?.confidence == .full {
                trustPill(icon: "checkmark.circle.fill", color: .green, text: "Controlled")
            } else {
                trustPill(icon: "circle", color: .secondary, text: "Read-only")
            }
        }
    }

    private func trustPill(icon: String, color: Color, text: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .scaledFont(size: 8)
            Text(text)
                .scaledFont(size: 9, weight: .medium)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(color.opacity(0.12))
        .clipShape(Capsule())
    }

    // MARK: - Reason Display

    @ViewBuilder
    private var reasonDisplay: some View {
        if let reasons = viewModel.controlState?.reasons, !reasons.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(reasons.prefix(3).enumerated()), id: \.offset) { _, reason in
                    HStack(spacing: 4) {
                        Text("\u{2022}")
                            .scaledFont(size: 9)
                            .foregroundStyle(.tertiary)
                        Text(reason.localizedDescription)
                            .scaledFont(size: 10)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                if let suggestion = reasons.first(where: { $0.suggestion != nil })?.suggestion {
                    HStack(spacing: 4) {
                        Image(systemName: "lightbulb.fill")
                            .scaledFont(size: 9)
                            .foregroundStyle(.yellow)
                        Text(suggestion)
                            .scaledFont(size: 10)
                            .foregroundStyle(.yellow)
                    }
                    .padding(.top, 1)
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    // MARK: - Condensed Status

    @ViewBuilder
    private var condensedStatus: some View {
        if let override = viewModel.chargeOverride {
            HStack {
                Circle()
                    .fill(.blue)
                    .frame(width: 6, height: 6)
                Text(override.mode == .untilUnplug
                     ? "Charging to 100% \u{2014} reverts on unplug"
                     : "Charging to 100%")
                    .scaledFont(.caption2)
                    .foregroundStyle(.blue)
                Spacer()
                Button {
                    viewModel.cancelChargeOverride()
                } label: {
                    Text("Cancel")
                }
                .buttonStyle(.capsuleSmall)
                .foregroundStyle(.blue)
            }
        } else if let state = viewModel.controlState, state.isDischarging {
            VStack(spacing: 4) {
                HStack {
                    Circle()
                        .fill(.orange)
                        .frame(width: 6, height: 6)
                    Text("\(viewModel.batteryStatus?.currentPercent ?? 0)% \u{2192} \(state.limitPercent)%")
                        .scaledFont(.caption2, monospacedDigit: true)
                        .foregroundStyle(.orange)
                    Spacer()
                    Button {
                        viewModel.updateDischargeEnabled(false)
                    } label: {
                        Text("Cancel")
                    }
                    .buttonStyle(.capsuleSmall)
                    .foregroundStyle(.orange)
                }
                if let current = viewModel.batteryStatus?.currentPercent, current > state.limitPercent {
                    let total = Double(100 - state.limitPercent)
                    let remaining = Double(current - state.limitPercent)
                    ProgressView(value: 1.0 - remaining / max(total, 1))
                        .tint(.orange)
                }
            }
        } else if let schedule = viewModel.activeSchedule {
            HStack(spacing: 4) {
                Image(systemName: "calendar.badge.clock")
                    .scaledFont(.caption2)
                    .foregroundStyle(.blue)
                Text(schedule.name)
                    .scaledFont(.caption2)
                    .foregroundStyle(.blue)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if viewModel.controlState?.confidence == .degraded {
            OverrideGuideView(
                causes: viewModel.detectedOverrideCauses,
                episode: OverrideDetector.shared.currentEpisode,
                onCheckAgain: { viewModel.runOverrideDetection() }
            )
        } else if viewModel.chargeControlEnabled, let state = viewModel.controlState {
            HStack(spacing: 4) {
                Circle()
                    .fill(.green)
                    .frame(width: 6, height: 6)
                Text(state.statusDescription)
                    .scaledFont(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if !viewModel.experimentalEnabled {
            HStack(spacing: 4) {
                Image(systemName: "info.circle")
                    .scaledFont(.caption2)
                    .foregroundStyle(.secondary)
                Text("Enable charge control in Settings.")
                    .scaledFont(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 4) {
                Image(systemName: "exclamationmark.circle")
                    .scaledFont(.caption2)
                    .foregroundStyle(.red)
                Text("Helper not connected — install in Settings.")
                    .scaledFont(.caption2)
                    .foregroundStyle(.red)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Toolbar

    private var toolbarRow: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    showStats.toggle()
                    if showStats { showTimeline = false }
                }
            } label: {
                Group {
                    if showStats {
                        Image(systemName: "chevron.left")
                    } else {
                        Image(lucide: Lucide.chartBar, pointSize: 12)
                    }
                }
            }
            .buttonStyle(.capsuleSmall)

            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    showTimeline.toggle()
                }
            } label: {
                Image(systemName: showTimeline ? "clock.fill" : "clock")
            }
            .buttonStyle(.capsuleSmall)
            .foregroundStyle(showTimeline ? .blue : .secondary)

            Spacer()

            if !showStats {
                if viewModel.supportsDischarge && viewModel.chargeControlEnabled
                    && viewModel.controlState?.isDischarging != true {
                    Button {
                        viewModel.updateDischargeEnabled(true)
                    } label: {
                        HStack(spacing: 3) {
                            Text("Discharge")
                            Image(systemName: "minus.circle")
                        }
                    }
                    .buttonStyle(.capsuleSmall)
                    .foregroundStyle(.orange)
                    .disabled(!viewModel.canStartDischarge)
                    .opacity(viewModel.canStartDischarge ? 1.0 : 0.5)
                }

                if viewModel.chargeControlEnabled
                    && viewModel.chargeLimitPercent < 100
                    && viewModel.batteryStatus?.isACConnected == true
                    && viewModel.chargeOverride == nil {
                    Button {
                        viewModel.startTopUp()
                    } label: {
                        HStack(spacing: 3) {
                            Text("Top Up")
                            Image(systemName: "plus.circle")
                        }
                    }
                    .buttonStyle(.capsuleSmall)
                    .foregroundStyle(.blue)
                }
            }
        }
    }

    // MARK: - Stats

    private var statsContent: some View {
        VStack(spacing: 8) {
            // Health
            statRow(icon: "heart.fill", label: "Health",
                    value: viewModel.batteryStatus.map { String(format: "%.1f%%", $0.healthPercent) } ?? "\u{2014}",
                    detail: viewModel.batteryStatus.map { "\($0.maxCapacity) / \($0.designCapacity) mAh" })

            // Battery percent (macOS vs hardware)
            if let status = viewModel.batteryStatus, let raw = status.rawPercent {
                statRow(icon: "percent", label: "Battery",
                        value: "\(status.currentPercent)%",
                        detail: "HW: \(raw)%")
            }

            // Cycles
            statRow(icon: "arrow.triangle.2.circlepath", label: "Cycle Count",
                    value: viewModel.batteryStatus.map { "\($0.cycleCount)" } ?? "\u{2014}",
                    detail: "of ~1000 recommended")

            // Temperature
            if let temp = viewModel.batteryStatus?.temperature, temp > 0 {
                statRow(icon: "thermometer.medium", label: "Temperature",
                        value: String(format: "%.1f\u{00B0}C", temp),
                        color: temperatureColor(temp))
            }

            // Power (hidden when idle / 0 mA)
            if let status = viewModel.batteryStatus, abs(status.amperage) > 0 {
                let watts = status.voltage * abs(status.amperage) / 1000.0
                statRow(icon: "bolt.circle", label: "Power",
                        value: String(format: "%.1f W", watts),
                        detail: String(format: "%.2fV / %.0f mA", status.voltage, status.amperage))
            }

            // Time estimates
            if let ttf = viewModel.batteryStatus?.timeToFull, ttf > 0 {
                statRow(icon: "clock.fill", label: "Time to Full", value: formatMinutes(ttf))
            }
            if let tte = viewModel.batteryStatus?.timeToEmpty, tte > 0 {
                statRow(icon: "clock", label: "Remaining", value: formatMinutes(tte))
            }

            // Power flow inline in stats
            if viewModel.showPowerFlow, let status = viewModel.batteryStatus {
                PowerFlowView(data: PowerFlowData.from(status))
                    .padding(.top, 4)
            }

            // Stress score
            if let stress = viewModel.todayStressScore, stress.score > 0 {
                Divider()
                stressScoreRow(stress)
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
                Text(stress.level.displayName)
                    .scaledFont(.subheadline, weight: .medium)
                    .foregroundStyle(stressColor(stress.level))
            }

            HStack(spacing: 12) {
                stressDetail(String(format: "%.0fh >90%%", stress.hoursAbove90))
                stressDetail(String(format: "%.0f\u{00B0}C avg", stress.avgChargingTemp))
                stressDetail(String(format: "%.1f cycles", stress.cyclesFraction))
            }

            if let suggestion = stress.suggestion {
                HStack(spacing: 4) {
                    Image(systemName: "lightbulb.fill")
                        .scaledFont(size: 9)
                        .foregroundStyle(.yellow)
                    Text(suggestion)
                        .scaledFont(size: 9)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .padding(.top, 1)
            }
        }
    }

    private func stressDetail(_ text: String) -> some View {
        Text(text)
            .scaledFont(size: 9, monospacedDigit: true)
            .foregroundStyle(.tertiary)
    }

    private func stressColor(_ level: StressLevel) -> Color {
        switch level {
        case .low: return .green
        case .medium: return .yellow
        case .high: return .red
        }
    }

    private func statRow(icon: String, label: String, value: String,
                         detail: String? = nil, color: Color? = nil) -> some View {
        HStack {
            Image(systemName: icon)
                .scaledFont(.caption)
                .foregroundStyle(color ?? .secondary)
                .frame(width: 16)
            Text(label)
                .scaledFont(.subheadline)
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text(value)
                    .scaledFont(.subheadline, weight: .medium, monospacedDigit: true)
                    .foregroundStyle(color ?? .primary)
                if let detail {
                    Text(detail)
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
                Image(lucide: Lucide.appWindowMac, pointSize: 12)
                Text("Open Aidente")
                    .scaledFont(.caption)
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                viewModel.onQuit()
                NSApp.terminate(nil)
            } label: {
                Image(lucide: Lucide.power, pointSize: 12)
                Text("Quit")
                    .scaledFont(.caption)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    // MARK: - Helpers

    private func healthColor(_ percent: Double) -> Color {
        switch percent {
        case ..<70: return .red
        case ..<85: return .yellow
        default: return .green
        }
    }

    private func temperatureColor(_ temp: Double) -> Color {
        switch temp {
        case ..<35: return .green
        case ..<40: return .yellow
        default: return .red
        }
    }

    private func formatMinutes(_ minutes: Int) -> String {
        let h = minutes / 60
        let m = minutes % 60
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m) min"
    }
}
