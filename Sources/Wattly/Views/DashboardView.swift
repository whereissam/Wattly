import SwiftUI
import Charts
import WattlyKit
import BatteryKit

/// Card-based dashboard showing all battery metrics at a glance.
struct DashboardView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var isPresented = false

    var body: some View {
        GeometryReader { proxy in
            let columns = dashboardColumnCount(for: proxy.size.width)

            ZStack {
                dashboardBackground
                    .ignoresSafeArea()

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        dashboardHero
                            .modifier(DashboardRevealModifier(index: 0, isPresented: isPresented))

                        // Full width: the diagram needs horizontal room for its labels.
                        if let status = viewModel.batteryStatus {
                            dashboardCard(index: 1) { powerFlowCard(status) }
                        }

                        MasonryLayout(columns: columns, spacing: 18) {
                            dashboardCard(index: 1) { batterySpecsCard }
                            dashboardCard(index: 2) { healthCard }
                            dashboardCard(index: 3) { powerAdapterCard }

                            dashboardCard(index: 5) { timeRemainingCard }
                            dashboardCard(index: 6) { cyclesCard }

                            dashboardCard(index: 8) { temperatureCard }
                            // Hidden when the draw can't be measured (on the adapter
                            // without SMC power keys); the Power Flow card explains why.
                            if let status = viewModel.batteryStatus, PowerFlowData.from(status).systemWattsKnown {
                                dashboardCard(index: 9) { powerConsumptionCard }
                            }

                            dashboardCard(index: 10) { lastCalibrationCard }
                            dashboardCard(index: 11) { maximumCapacityCard }
                            dashboardCard(index: 12) { chargeStatusCard }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 26)
                }
            }
            .navigationTitle("Dashboard")
            .onAppear {
                guard !isPresented else { return }
                withAnimation(.smooth(duration: 0.75)) {
                    isPresented = true
                }
            }
        }
    }

    // MARK: - Row 1

    private var batterySpecsCard: some View {
        MetricCard(title: "Battery Specs", icon: Image(systemName: "cpu"), iconColor: .purple) {
            VStack(alignment: .leading, spacing: 6) {
                specRow("Model", viewModel.hardwareInfo?.modelIdentifier ?? "Unknown")
                specRow("Chip", viewModel.hardwareInfo?.chipName ?? "Unknown")
                if let mfg = viewModel.batteryStatus?.manufactureDate {
                    specRow("Manufactured", mfg.formatted(date: .abbreviated, time: .omitted))
                }
                if let age = viewModel.batteryAge {
                    specRow("Battery Age", age)
                }
            }
        }
    }

    private var healthCard: some View {
        MetricCard(title: "Battery Health", icon: Image(lucide: Lucide.heartPulse), iconColor: healthColor) {
            VStack(alignment: .leading, spacing: 4) {
                primaryValue(
                    viewModel.batteryStatus.map { String(format: "%.1f%%", $0.healthPercent) } ?? "--"
                )

                if let status = viewModel.batteryStatus {
                    dashboardProgress(value: min(status.healthPercent, 100), total: 100, tint: healthColor)
                        .padding(.vertical, 4)

                    Text("\(status.maxCapacity) / \(status.designCapacity) mAh")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }

                if let delta = BatteryHistory.shared.healthDelta(days: 30) {
                    Text(String(format: "%+.2f%%/30d", delta))
                        .scaledFont(.caption)
                        .foregroundStyle(delta < 0 ? .red : .green)
                }

            }
        }
    }


    private var powerAdapterCard: some View {
        MetricCard(title: "Power Adapter", icon: Image(systemName: "powerplug.fill"), iconColor: .green) {
            VStack(alignment: .leading, spacing: 6) {
                if viewModel.batteryStatus?.isACConnected == true {
                    if let name = viewModel.batteryStatus?.adapterName, !name.isEmpty {
                        Text(verbatim: name)
                            .scaledFont(.callout, weight: .medium)
                    }
                    if let watts = viewModel.batteryStatus?.adapterWatts {
                        primaryValue(String(format: "%.0fW", watts))
                    }
                    if let v = viewModel.batteryStatus?.adapterVoltage,
                       let a = viewModel.batteryStatus?.adapterAmperage {
                        Text(String(format: "%.1fV / %.1fA", v, a))
                            .scaledFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("Not Connected")
                        .scaledFont(size: 20, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Row 2

    private var batteryLevelCard: some View {
        MetricCard(title: "Battery Level", icon: Image(systemName: "battery.100percent"), iconColor: .green) {
            VStack(alignment: .leading, spacing: 4) {
                primaryValue("\(viewModel.batteryStatus?.currentPercent ?? 0)%")

                HStack(spacing: 4) {
                    Image(systemName: viewModel.batteryStatus?.isACConnected == true
                          ? "powerplug.fill" : "battery.100percent")
                        .scaledFont(.caption2)
                        .foregroundStyle(.secondary)
                    Text(viewModel.batteryStatus?.powerSourceDescription ?? "Unknown")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }

                if viewModel.chargeControlEnabled {
                    Text("Limit: \(viewModel.chargeLimitPercent)%")
                        .scaledFont(.caption)
                        .foregroundStyle(Brand.accent)
                }
            }
        }
    }

    private var timeRemainingCard: some View {
        MetricCard(title: "Time Remaining", icon: Image(lucide: Lucide.clock), iconColor: .indigo) {
            VStack(alignment: .leading, spacing: 4) {
                if let ttf = viewModel.batteryStatus?.timeToFull, ttf > 0 {
                    primaryValue(formatMinutes(ttf))
                    Text("until full")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                } else if let tte = viewModel.batteryStatus?.timeToEmpty, tte > 0 {
                    primaryValue(formatMinutes(tte))
                    Text("until empty")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    primaryValue("--")
                    Text(localized: timeRemainingCaption)
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Caption under "--" when macOS gives no time estimate.
    private var timeRemainingCaption: String {
        guard let status = viewModel.batteryStatus else { return "Calculating..." }
        guard status.isACConnected else { return "Calculating..." }
        if status.currentPercent >= 100 { return "Fully charged" }
        return status.isCharging ? "Calculating..." : "On power adapter, not charging"
    }

    private var cyclesCard: some View {
        MetricCard(title: "Battery Cycles", icon: Image(lucide: Lucide.rotateCcw), iconColor: .blue) {
            VStack(alignment: .leading, spacing: 4) {
                primaryValue("\(viewModel.batteryStatus?.cycleCount ?? 0)")

                Text("of ~1000 recommended")
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)

                if let delta = BatteryHistory.shared.cyclesDelta(days: 30) {
                    Text("+\(delta) in 30 days")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }

            }
        }
    }


    // MARK: - Row 3

    private func powerFlowCard(_ status: BatteryStatus) -> some View {
        MetricCard(title: "Power Flow", icon: Image(systemName: "arrow.left.arrow.right"), iconColor: .teal) {
            PowerFlowView(data: PowerFlowData.from(status))
        }
    }

    private var temperatureCard: some View {
        MetricCard(title: "Battery Temperature", icon: Image(systemName: "thermometer.medium"), iconColor: tempColor) {
            VStack(alignment: .leading, spacing: 4) {
                if let temp = viewModel.batteryStatus?.temperature, temp > 0 {
                    primaryValue(String(format: "%.1f\u{00B0}C", temp))

                    Text(localized: temperatureLabel(temp))
                        .scaledFont(.caption)
                        .foregroundStyle(tempColor)
                } else {
                    primaryValue("--")
                }
            }
        }
    }

    private var powerConsumptionCard: some View {
        MetricCard(title: "Power Consumption", icon: Image(lucide: Lucide.gauge), iconColor: .orange) {
            VStack(alignment: .leading, spacing: 4) {
                if let status = viewModel.batteryStatus {
                    let flow = PowerFlowData.from(status)
                    if flow.systemWattsKnown {
                        primaryValue(String(format: "%.1f W", flow.systemWatts))
                        Text("System draw")
                            .scaledFont(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        primaryValue("—")
                        Text("Not measurable while on the power adapter")
                            .scaledFont(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Text(String(format: "%.2fV / %.0f mA", status.voltage, status.amperage))
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    primaryValue("-- W")
                }

                powerHistorySparkline
            }
        }
    }

    @ViewBuilder
    private var powerHistorySparkline: some View {
        let samples = PowerHistory.shared.recentHours(24)
        if samples.count >= 2 {
            VStack(alignment: .leading, spacing: 2) {
                Chart(samples, id: \.hourStart) { sample in
                    AreaMark(
                        x: .value("Hour", sample.hourStart),
                        y: .value("Watts", sample.averageWatts)
                    )
                    .foregroundStyle(.orange.opacity(0.15))
                    LineMark(
                        x: .value("Hour", sample.hourStart),
                        y: .value("Watts", sample.averageWatts)
                    )
                    .foregroundStyle(.orange)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(height: 40)

                if let avg = PowerHistory.shared.averageWatts(overLast: 24) {
                    Text(String(format: "Last 24h avg: %.1f W", avg))
                        .scaledFont(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Row 4

    private var lastCalibrationCard: some View {
        MetricCard(title: "Last Calibration", icon: Image(lucide: Lucide.badgeCheck), iconColor: calibrationColor) {
            VStack(alignment: .leading, spacing: 4) {
                if let date = viewModel.lastCalibrationDate {
                    Text(date.formatted(date: .abbreviated, time: .omitted))
                        .scaledFont(.callout, weight: .medium)

                    let days = Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 0
                    Text("\(days) days ago")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)

                    if days > 90 {
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .scaledFont(.caption2)
                                .foregroundStyle(.yellow)
                            Text("Consider recalibrating")
                                .scaledFont(.caption2)
                                .foregroundStyle(.yellow)
                        }
                    }
                } else {
                    Text("Never")
                        .scaledFont(size: 20, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                    Text("No calibration recorded")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var maximumCapacityCard: some View {
        MetricCard(title: "Maximum Capacity", icon: Image(systemName: "battery.100percent.bolt"), iconColor: .mint) {
            VStack(alignment: .leading, spacing: 4) {
                if let status = viewModel.batteryStatus {
                    primaryValue("\(status.maxCapacity) mAh")

                    Text("Design: \(status.designCapacity) mAh")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)

                    let wear = max(0, 100.0 - status.healthPercent)
                    Text(String(format: "%.1f%% wear", wear))
                        .scaledFont(.caption)
                        .foregroundStyle(wear > 20 ? .orange : .secondary)
                } else {
                    Text("-- mAh")
                        .scaledFont(size: 32, weight: .medium, design: .rounded)
                }

            }
        }
    }


    private var chargeStatusCard: some View {
        MetricCard(title: "Charge Status", icon: Image(systemName: "bolt.batteryblock"), iconColor: statusColor) {
            VStack(alignment: .leading, spacing: 4) {
                Text(localized: chargeStatusLabel)
                    .scaledFont(size: 20, weight: .medium, design: .rounded)

                if let state = viewModel.controlState {
                    Text(localized: state.statusDescription)
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)

                    if state.confidence == .degraded {
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .scaledFont(.caption2)
                                .foregroundStyle(.yellow)
                            Text("Confidence degraded")
                                .scaledFont(.caption2)
                                .foregroundStyle(.yellow)
                        }
                    }
                }

                if viewModel.controlState?.isHeatProtectionActive == true {
                    HStack(spacing: 4) {
                        Image(systemName: "thermometer.sun.fill")
                            .scaledFont(.caption2)
                            .foregroundStyle(.red)
                        Text("Heat protection active")
                            .scaledFont(.caption2)
                            .foregroundStyle(.red)
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    @ViewBuilder
    private func dashboardCard<Content: View>(index: Int, @ViewBuilder content: () -> Content) -> some View {
        content()
            .modifier(DashboardRevealModifier(index: index, isPresented: isPresented))
    }

    private var dashboardHero: some View {
        VStack(alignment: .leading, spacing: 18) {
            heroHeadline
            dashboardProgress(
                value: Double(viewModel.batteryStatus?.currentPercent ?? 0),
                total: 100,
                tint: batteryTint,
                limit: viewModel.chargeControlEnabled ? Double(viewModel.chargeLimitPercent) : nil
            )
            heroStatsRow
            heroPillsRow
        }
        .glassCard(.prominent)
    }

    private var heroHeadline: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text("\(viewModel.batteryStatus?.currentPercent ?? 0)%")
                .scaledFont(size: 56, weight: .semibold, design: .rounded, monospacedDigit: true)
                .contentTransition(.numericText())

            VStack(alignment: .leading, spacing: 6) {
                DashboardStatusPill(
                    title: viewModel.batteryStatus?.isACConnected == true ? "On power adapter" : "On battery",
                    tint: nil
                )
                Text(localized: heroSummary)
                    .scaledFont(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    /// Equal-width stat tiles so values line up regardless of label length.
    private var heroStatsRow: some View {
        HStack(spacing: 10) {
            statTile(
                title: "Health",
                value: String(format: "%.1f%%", viewModel.batteryStatus?.healthPercent ?? 0),
                tint: healthColor
            )
            statTile(
                title: "Cycles",
                value: "\(viewModel.batteryStatus?.cycleCount ?? 0)",
                tint: Brand.accent
            )
            statTile(
                title: "Temperature",
                value: heroTemperatureValue,
                tint: tempColor
            )
        }
    }

    private var heroPillsRow: some View {
        HStack(spacing: 10) {
            DashboardStatusPill(title: chargeStatusLabel, tint: nil)

            if viewModel.chargeControlEnabled {
                DashboardStatusPill(title: String(localized: "Limit \(viewModel.chargeLimitPercent)%"), tint: nil)
            }

            if let adapterWatts = viewModel.batteryStatus?.adapterWatts,
               viewModel.batteryStatus?.isACConnected == true {
                DashboardStatusPill(title: String(localized: "\(Int(adapterWatts.rounded())) W adapter"), tint: nil)
            }
        }
    }

    private var dashboardBackground: some View {
        PageBackground(primary: batteryTint, secondary: healthColor)
    }

    private func primaryValue(_ value: String) -> some View {
        Text(value)
            .scaledFont(size: 32, weight: .medium, design: .rounded, monospacedDigit: true)
            .contentTransition(.numericText())
    }

    /// Progress bar. The brand-green bar gets the icon's gradient, and `limit`
    /// draws the icon's dotted line at the charge limit.
    private func dashboardProgress(value: Double, total: Double, tint: Color, limit: Double? = nil) -> some View {
        GeometryReader { proxy in
            let safeTotal = max(total, 1)
            let ratio = max(0, min(value / safeTotal, 1))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule()
                    .fill(tint == Brand.accent
                          ? AnyShapeStyle(LinearGradient(colors: [Brand.green, Brand.greenBright],
                                                         startPoint: .leading, endPoint: .trailing))
                          : AnyShapeStyle(tint))
                    .frame(width: max(8, proxy.size.width * ratio))
                if let limit {
                    let x = proxy.size.width * max(0, min(limit / safeTotal, 1))
                    Path { path in
                        path.move(to: CGPoint(x: x, y: -4))
                        path.addLine(to: CGPoint(x: x, y: proxy.size.height + 4))
                    }
                    .stroke(Color.white.opacity(0.9),
                            style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0.1, 4]))
                }
            }
        }
        .frame(height: 10)
        .animation(.smooth(duration: 0.6), value: value)
        .accessibilityHidden(true)
    }

    private func statTile(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(localized: title)
                .scaledFont(.caption, weight: .medium)
                .foregroundStyle(.secondary)
            Text(value)
                .scaledFont(.title3, weight: .semibold, monospacedDigit: true)
                .foregroundStyle(tint == .green || tint == .blue || tint == Brand.accent ? Color.primary : tint)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var heroSummary: String {
        if viewModel.controlState?.isHeatProtectionActive == true {
            return "Charging is paused while battery temperature stays elevated."
        }
        if viewModel.controlState?.isInhibiting == true {
            return "Charge limit is holding steady to reduce unnecessary wear."
        }
        if viewModel.batteryStatus?.isCharging == true {
            return "Power is flowing in now, with headroom available for top-off."
        }
        if viewModel.batteryStatus?.isACConnected == true {
            return "Adapter power is covering system load without active charging."
        }
        return "The Mac is currently running from battery reserve."
    }

    /// The battery bar always uses the brand green; status is told by the text, not the hue.
    private var batteryTint: Color { Brand.accent }

    private var heroTemperatureValue: String {
        guard let temp = viewModel.batteryStatus?.temperature, temp > 0 else { return "--" }
        return String(format: "%.1f\u{00B0}C", temp)
    }

    private func dashboardColumnCount(for width: CGFloat) -> Int {
        switch width {
        // Width is the detail pane (window minus sidebar): ~680pt in the default
        // 900pt window, which should already show two columns.
        case ..<560: return 1
        case ..<980: return 2
        default: return 3
        }
    }

    private func specRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(localized: label)
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .scaledFont(.caption, weight: .medium)
        }
    }

    private var healthColor: Color {
        guard let hp = viewModel.batteryStatus?.healthPercent else { return .secondary }
        return BatteryColors.health(hp)
    }

    private var tempColor: Color {
        guard let temp = viewModel.batteryStatus?.temperature else { return .secondary }
        return BatteryColors.temperature(temp)
    }

    private func temperatureLabel(_ temp: Double) -> String {
        BatteryColors.temperatureLabel(temp)
    }

    private var statusColor: Color {
        if viewModel.controlState?.isHeatProtectionActive == true { return .red }
        if viewModel.batteryStatus?.isCharging == true { return .green }
        return .secondary
    }

    private var calibrationColor: Color {
        guard let date = viewModel.lastCalibrationDate else { return .secondary }
        let days = Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 0
        return days > 90 ? .yellow : .green
    }

    private var chargeStatusLabel: String {
        if viewModel.controlState?.isHeatProtectionActive == true {
            return "Paused (Heat)"
        }
        if viewModel.controlState?.isInhibiting == true {
            return "Limit Reached"
        }
        if viewModel.batteryStatus?.isCharging == true {
            return "Charging"
        }
        if viewModel.batteryStatus?.isACConnected == true {
            return "On AC Power"
        }
        return "On Battery"
    }

    private func formatMinutes(_ minutes: Int) -> String {
        BatteryFormat.minutes(minutes)
    }
}

private struct DashboardStatusPill: View {
    let title: String
    /// nil = neutral pill with no status dot.
    let tint: Color?

    var body: some View {
        HStack(spacing: 8) {
            if let tint {
                Circle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
            }

            Text(localized: title)
                .scaledFont(.caption, weight: .medium)
        }
        .foregroundStyle(.primary.opacity(0.8))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
    }
}

private struct DashboardRevealModifier: ViewModifier {
    let index: Int
    let isPresented: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isPresented ? 1 : 0)
            .offset(y: isPresented ? 0 : 22)
            .scaleEffect(isPresented ? 1 : 0.985)
            .animation(
                .spring(response: 0.58, dampingFraction: 0.86)
                    .delay(Double(index) * 0.035),
                value: isPresented
            )
    }
}

// MARK: - Masonry Layout

/// Pinterest-style masonry layout that places each subview in the shortest column.
struct MasonryLayout: Layout {
    let columns: Int
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 300
        let columnWidth = (width - CGFloat(columns - 1) * spacing) / CGFloat(columns)
        var columnHeights = Array(repeating: CGFloat(0), count: columns)

        for subview in subviews {
            let shortest = columnHeights.enumerated().min(by: { $0.element < $1.element })!.offset
            let gap: CGFloat = columnHeights[shortest] > 0 ? spacing : 0
            let size = subview.sizeThatFits(.init(width: columnWidth, height: nil))
            columnHeights[shortest] += gap + size.height
        }

        return CGSize(width: width, height: columnHeights.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let columnWidth = (bounds.width - CGFloat(columns - 1) * spacing) / CGFloat(columns)
        var columnHeights = Array(repeating: CGFloat(0), count: columns)

        for subview in subviews {
            let shortest = columnHeights.enumerated().min(by: { $0.element < $1.element })!.offset
            let gap: CGFloat = columnHeights[shortest] > 0 ? spacing : 0
            let x = bounds.minX + CGFloat(shortest) * (columnWidth + spacing)
            let y = bounds.minY + columnHeights[shortest] + gap
            let size = subview.sizeThatFits(.init(width: columnWidth, height: nil))

            subview.place(at: CGPoint(x: x, y: y), proposal: .init(width: columnWidth, height: size.height))
            columnHeights[shortest] += gap + size.height
        }
    }
}
