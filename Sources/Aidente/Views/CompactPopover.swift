import SwiftUI
import AidenteKit

/// Menu bar popover — clean, AlDente-inspired layout.
/// Uses native NSPopover background (no custom background needed).
struct CompactPopover: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var showStats = false
    @State private var showTimeline = false
    @State private var showWarnings = false

    var body: some View {
        VStack(spacing: 0) {
            // Contextual banners (only when something needs attention)
            bannerStack

            // Hero: battery percentage + health ring
            headerSection

            // Mode selector + quick actions
            if viewModel.experimentalEnabled {
                modeSelector
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)

                quickActions
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }

            Divider()
                .padding(.horizontal, 12)

            // Main: slider + status or stats
            if showStats {
                statsContent
                    .padding(16)
            } else {
                controlContent
                    .padding(16)
            }

            Divider()
                .padding(.horizontal, 12)

            // Footer
            footerSection
        }
        .padding(.vertical, 8)
        .frame(width: 340)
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
                    .foregroundStyle(.purple)
                Text("Another session is controlling charging")
                    .scaledFont(.caption)
                    .foregroundStyle(.purple)
                Spacer()
                Button("Take Control") {
                    viewModel.takeSessionControl()
                }
                .buttonStyle(.capsuleSmall)
                .foregroundStyle(.purple)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(.purple.opacity(0.08))
        }

        if viewModel.controlState?.isHeatProtectionActive == true {
            banner(icon: "thermometer.sun.fill", text: "Heat protection active — charging paused", tint: .red)
        }

        if viewModel.isCalibrating, let calState = viewModel.calibrationState {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .foregroundStyle(.orange)
                    Text(calState.phaseDescription)
                        .scaledFont(.caption, weight: .medium)
                        .foregroundStyle(.orange)
                }
                ProgressView(value: calState.progress)
                    .tint(.orange)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(.orange.opacity(0.08))
        }
    }

    private func banner(icon: String, text: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(tint)
            Text(text)
                .scaledFont(.caption)
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.08))
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                // Big battery percentage
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(viewModel.batteryStatus?.currentPercent ?? 0)%")
                        .scaledFont(size: 42, weight: .medium, design: .rounded, monospacedDigit: true)
                        .contentTransition(.numericText())

                    if viewModel.showHardwarePercent,
                       let raw = viewModel.batteryStatus?.rawPercent,
                       raw != viewModel.batteryStatus?.currentPercent {
                        Text("HW \(raw)%")
                            .scaledFont(size: 14, weight: .medium, design: .rounded, monospacedDigit: true)
                            .foregroundStyle(.secondary)
                    }
                }

                // Status line
                Text(statusHeadline)
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)

                // Source + status badges
                HStack(spacing: 6) {
                    badge(
                        icon: viewModel.batteryStatus?.isACConnected == true ? "powerplug.fill" : "battery.100percent",
                        text: viewModel.batteryStatus?.powerSourceDescription ?? "Unknown"
                    )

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
                            .stroke(healthColor(status.healthPercent), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: 0) {
                            Text("\(Int(status.healthPercent))%")
                                .scaledFont(size: 12, weight: .semibold, monospacedDigit: true)
                            Text("Health")
                                .scaledFont(size: 8, weight: .medium)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 52, height: 52)

                    if let delta = BatteryHistory.shared.healthDelta(days: 30) {
                        Text(String(format: "%+.1f%%/30d", delta))
                            .scaledFont(size: 9)
                            .foregroundStyle(delta < 0 ? .red : .green)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - Mode Selector

    private var modeSelector: some View {
        HStack(spacing: 4) {
            ForEach(AidenteMode.selectableModes, id: \.rawValue) { mode in
                Button {
                    withAnimation(.snappy(duration: 0.22)) {
                        viewModel.setMode(mode)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: mode.iconName)
                            .scaledFont(.caption2, weight: .semibold)
                        Text(mode.displayName)
                            .scaledFont(.caption, weight: .medium)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(viewModel.currentMode == mode
                                  ? .white.opacity(0.1)
                                  : .white.opacity(0.04))
                    )
                    .foregroundStyle(viewModel.currentMode == mode ? .primary : .secondary)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Quick Actions

    @ViewBuilder
    private var quickActions: some View {
        let hasAny = viewModel.canChargeByMorning || viewModel.canPauseTonight || viewModel.canChargeToFullNow
        if hasAny {
            HStack(spacing: 4) {
                if viewModel.canChargeToFullNow {
                    quickActionButton(icon: "bolt.fill", label: "Full now") {
                        viewModel.chargeToFullNow()
                    }
                }
                if viewModel.canChargeByMorning {
                    quickActionButton(icon: "sunrise.fill", label: "By morning") {
                        viewModel.chargeByTomorrowMorning()
                    }
                }
                if viewModel.canPauseTonight {
                    quickActionButton(icon: "moon.fill", label: "Pause tonight") {
                        viewModel.pauseChargingTonight()
                    }
                }
            }
        }
    }

    private func quickActionButton(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .scaledFont(.caption2)
                Text(label)
                    .scaledFont(.caption, weight: .medium)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.white.opacity(0.04))
            )
            .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Controls

    private var controlContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Toolbar: Limit badge + Discharge + Top Up + stats
            HStack(spacing: 6) {
                // Limit badge
                Text("Limit: \(viewModel.chargeLimitPercent)%")
                    .scaledFont(.caption, weight: .medium)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.white.opacity(0.06), in: Capsule())

                Spacer()

                // Discharge button
                if viewModel.supportsDischarge && viewModel.chargeControlEnabled
                    && viewModel.controlState?.isDischarging != true {
                    Button {
                        viewModel.updateDischargeEnabled(true)
                    } label: {
                        HStack(spacing: 4) {
                            Text("Discharge")
                            Image(systemName: "minus.circle")
                        }
                        .scaledFont(.caption, weight: .medium)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.white.opacity(0.06), in: Capsule())
                    .foregroundStyle(.secondary)
                    .disabled(!viewModel.canStartDischarge)
                    .opacity(viewModel.canStartDischarge ? 1.0 : 0.5)
                }

                // Top Up button
                if viewModel.chargeControlEnabled
                    && viewModel.chargeLimitPercent < 100
                    && viewModel.batteryStatus?.isACConnected == true
                    && viewModel.chargeOverride == nil {
                    Button {
                        viewModel.startTopUp()
                    } label: {
                        HStack(spacing: 4) {
                            Text("Top Up")
                            Image(systemName: "plus.circle")
                        }
                        .scaledFont(.caption, weight: .medium)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.white.opacity(0.06), in: Capsule())
                    .foregroundStyle(.secondary)
                }

                // Stats button
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        showStats.toggle()
                    }
                } label: {
                    Image(systemName: "square.grid.2x2")
                        .scaledFont(.caption)
                }
                .buttonStyle(.plain)
                .padding(7)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                .foregroundStyle(.secondary)
            }

            // Charge limit slider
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

            // Condensed status
            condensedStatus

            // Warning details (expandable)
            if shouldOfferWarningDetails {
                warningToggleRow
            }

            if showWarnings {
                reasonDisplay
            }

            // Timeline
            if showTimeline {
                CompactTimelineView(events: viewModel.recentTimelineEvents)
                    .padding(.top, 2)
            }
        }
    }

    // MARK: - Status Badges

    private func badge(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .scaledFont(.caption2, weight: .semibold)
            Text(text)
                .scaledFont(.caption, weight: .medium)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.white.opacity(0.06), in: Capsule())
    }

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
        HStack(spacing: 4) {
            Image(systemName: icon)
                .scaledFont(.caption2, weight: .semibold)
            Text(text)
                .scaledFont(.caption, weight: .medium)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(color.opacity(0.1), in: Capsule())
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
                     ? "Charging to 100% — reverts on unplug"
                     : "Charging to 100%")
                    .scaledFont(.caption)
                    .foregroundStyle(.blue)
                Spacer()
                Button("Cancel") {
                    viewModel.cancelChargeOverride()
                }
                .buttonStyle(.capsuleSmall)
                .foregroundStyle(.blue)
            }
        } else if let state = viewModel.controlState, state.isDischarging {
            HStack {
                Circle()
                    .fill(.orange)
                    .frame(width: 6, height: 6)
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
                    .foregroundStyle(.blue)
                Text(schedule.name)
                    .scaledFont(.caption)
                    .foregroundStyle(.blue)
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
                Circle()
                    .fill(.green)
                    .frame(width: 6, height: 6)
                Text(state.statusDescription)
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
                        Text(suggestion)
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
                Image(systemName: showWarnings ? "chevron.down.circle.fill" : "exclamationmark.triangle.fill")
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
                PowerFlowView(data: PowerFlowData.from(status))
                    .padding(.top, 4)
            }

            if let stress = viewModel.todayStressScore, stress.score > 0 {
                Divider()
                stressScoreRow(stress)
            }

            // Back to controls
            HStack {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        showStats = false
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .scaledFont(.caption)
                        Text("Back")
                            .scaledFont(.caption)
                    }
                }
                .buttonStyle(.plain)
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
                .foregroundStyle(showTimeline ? .blue : .secondary)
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
                Text(stress.level.displayName)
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
                    Text(suggestion)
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
                HStack(spacing: 4) {
                    Image(systemName: "macwindow")
                        .scaledFont(.caption)
                    Text("Open Aidente")
                        .scaledFont(.caption)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)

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
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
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
        guard let reasons = viewModel.controlState?.reasons else { return false }
        return !reasons.isEmpty
    }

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

    private func stressColor(_ level: StressLevel) -> Color {
        switch level {
        case .low: return .green
        case .medium: return .yellow
        case .high: return .red
        }
    }

    private func formatMinutes(_ minutes: Int) -> String {
        let h = minutes / 60
        let m = minutes % 60
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m) min"
    }
}
