import SwiftUI
import Charts
import AidenteKit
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

                        MasonryLayout(columns: columns, spacing: 18) {
                            dashboardCard(index: 1) { batterySpecsCard }
                            dashboardCard(index: 2) { healthCard }
                            dashboardCard(index: 3) { powerAdapterCard }

                            dashboardCard(index: 4) { batteryLevelCard }
                            dashboardCard(index: 5) { timeRemainingCard }
                            dashboardCard(index: 6) { cyclesCard }

                            if let status = viewModel.batteryStatus {
                                dashboardCard(index: 7) { powerFlowCard(status) }
                            }
                            dashboardCard(index: 8) { temperatureCard }
                            dashboardCard(index: 9) { powerConsumptionCard }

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
                specRow("Chip", viewModel.hardwareInfo?.chipFamily.rawValue ?? "Unknown")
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

                healthSparkline
            }
        }
    }

    @ViewBuilder
    private var healthSparkline: some View {
        let samples = Array(BatteryHistory.shared.allSamples.suffix(30))
        if samples.count >= 2 {
            Chart(samples, id: \.date) { sample in
                AreaMark(
                    x: .value("Date", sample.date),
                    y: .value("Health", sample.healthPercent)
                )
                .foregroundStyle(.green.opacity(0.2))
                LineMark(
                    x: .value("Date", sample.date),
                    y: .value("Health", sample.healthPercent)
                )
                .foregroundStyle(.green)
                .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: 40)
        }
    }

    private var powerAdapterCard: some View {
        MetricCard(title: "Power Adapter", icon: Image(systemName: "powerplug.fill"), iconColor: .green) {
            VStack(alignment: .leading, spacing: 6) {
                if viewModel.batteryStatus?.isACConnected == true {
                    if let name = viewModel.batteryStatus?.adapterName, !name.isEmpty {
                        Text(name)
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
                        .foregroundStyle(.blue)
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
                    Text(viewModel.batteryStatus?.isACConnected == true ? "Fully charged" : "Calculating...")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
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

                cyclesSparkline
            }
        }
    }

    @ViewBuilder
    private var cyclesSparkline: some View {
        let samples = Array(BatteryHistory.shared.allSamples.suffix(30))
        if samples.count >= 2 {
            Chart(samples, id: \.date) { sample in
                LineMark(
                    x: .value("Date", sample.date),
                    y: .value("Cycles", sample.cycleCount)
                )
                .foregroundStyle(.blue)
                .lineStyle(StrokeStyle(lineWidth: 1.5))
                .interpolationMethod(.stepEnd)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: 40)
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

                    Text(temperatureLabel(temp))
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
                    primaryValue(String(format: "%.1f W", flow.systemWatts))

                    Text("System draw")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)

                    Text(String(format: "%.2fV / %.0f mA", status.voltage, status.amperage))
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    primaryValue("-- W")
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

                capacitySparkline
            }
        }
    }

    @ViewBuilder
    private var capacitySparkline: some View {
        let samples = Array(BatteryHistory.shared.allSamples.suffix(30))
        if samples.count >= 2 {
            Chart(samples, id: \.date) { sample in
                LineMark(
                    x: .value("Date", sample.date),
                    y: .value("Capacity", sample.maxCapacity)
                )
                .foregroundStyle(.mint)
                .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: 40)
        }
    }

    private var chargeStatusCard: some View {
        MetricCard(title: "Charge Status", icon: Image(systemName: "bolt.batteryblock"), iconColor: statusColor) {
            VStack(alignment: .leading, spacing: 4) {
                Text(chargeStatusLabel)
                    .scaledFont(size: 20, weight: .medium, design: .rounded)

                if let state = viewModel.controlState {
                    Text(state.statusDescription)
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
        return VStack(alignment: .leading, spacing: 18) {
            heroTopRow
            VStack(alignment: .leading, spacing: 10) {
                dashboardProgress(value: Double(viewModel.batteryStatus?.currentPercent ?? 0), total: 100, tint: batteryTint)
                heroPillsRow
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(nsColor: .windowBackgroundColor).opacity(0.92),
                            batteryTint.opacity(0.1),
                            Color(nsColor: .controlBackgroundColor).opacity(0.82)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(.ultraThinMaterial.opacity(0.65))
                }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            .white.opacity(0.32),
                            batteryTint.opacity(0.16),
                            .white.opacity(0.08)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: batteryTint.opacity(0.18), radius: 30, x: 0, y: 18)
    }

    private var heroTopRow: some View {
        HStack(alignment: .top, spacing: 20) {
            heroHeadline
            Spacer(minLength: 0)
            heroStatsColumn
        }
    }

    private var heroHeadline: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("Battery overview")
                    .scaledFont(.caption, weight: .semibold)
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                DashboardStatusPill(
                    title: viewModel.batteryStatus?.isACConnected == true ? "AC connected" : "On battery",
                    tint: viewModel.batteryStatus?.isACConnected == true ? .green : .orange
                )
            }

            Text("\(viewModel.batteryStatus?.currentPercent ?? 0)%")
                .scaledFont(size: 54, weight: .semibold, design: .rounded, monospacedDigit: true)
                .contentTransition(.numericText())

            Text(heroSummary)
                .scaledFont(size: 18, weight: .medium, design: .rounded)
                .foregroundStyle(.primary.opacity(0.75))
        }
    }

    private var heroStatsColumn: some View {
        VStack(alignment: .trailing, spacing: 10) {
            statusLine(
                title: "Health",
                value: String(format: "%.1f%%", viewModel.batteryStatus?.healthPercent ?? 0),
                tint: healthColor
            )
            statusLine(
                title: "Cycles",
                value: "\(viewModel.batteryStatus?.cycleCount ?? 0)",
                tint: .blue
            )
            statusLine(
                title: "Temperature",
                value: heroTemperatureValue,
                tint: tempColor
            )
        }
    }

    private var heroPillsRow: some View {
        HStack(spacing: 10) {
            DashboardStatusPill(title: chargeStatusLabel, tint: statusColor)

            if viewModel.chargeControlEnabled {
                DashboardStatusPill(title: "Limit \(viewModel.chargeLimitPercent)%", tint: .blue)
            }

            if let adapterWatts = viewModel.batteryStatus?.adapterWatts,
               viewModel.batteryStatus?.isACConnected == true {
                DashboardStatusPill(title: String(format: "%.0fW adapter", adapterWatts), tint: .green)
            }
        }
    }

    private var dashboardBackground: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)

            LinearGradient(
                colors: [
                    batteryTint.opacity(0.1),
                    .clear,
                    healthColor.opacity(0.08)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(batteryTint.opacity(0.1))
                .frame(width: 420, height: 420)
                .blur(radius: 100)
                .offset(x: -280, y: -160)

            Circle()
                .fill(healthColor.opacity(0.08))
                .frame(width: 360, height: 360)
                .blur(radius: 90)
                .offset(x: 340, y: -120)
        }
    }

    private func primaryValue(_ value: String) -> some View {
        Text(value)
            .scaledFont(size: 32, weight: .medium, design: .rounded, monospacedDigit: true)
            .contentTransition(.numericText())
    }

    private func dashboardProgress(value: Double, total: Double, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { proxy in
                let safeTotal = max(total, 1)
                let ratio = max(0, min(value / safeTotal, 1))

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(0.07))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [tint.opacity(0.95), tint.opacity(0.4)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(10, proxy.size.width * ratio))
                }
            }
            .frame(height: 10)
            .animation(.smooth(duration: 0.6), value: value)

            Text(String(format: "%.0f / %.0f", value, total))
                .scaledFont(.caption2, weight: .medium, monospacedDigit: true)
                .foregroundStyle(.secondary)
        }
    }

    private func statusLine(title: String, value: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(tint)
                .frame(width: 8, height: 8)
                .shadow(color: tint.opacity(0.35), radius: 6)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .scaledFont(.caption2, weight: .medium)
                    .foregroundStyle(.secondary)
                Text(value)
                    .scaledFont(.callout, weight: .semibold, monospacedDigit: true)
                    .contentTransition(.numericText())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.white.opacity(0.06))
        )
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

    private var batteryTint: Color {
        if viewModel.batteryStatus?.isACConnected == true {
            return .green
        }
        return .blue
    }

    private var heroTemperatureValue: String {
        guard let temp = viewModel.batteryStatus?.temperature, temp > 0 else { return "--" }
        return String(format: "%.1f\u{00B0}C", temp)
    }

    private func dashboardColumnCount(for width: CGFloat) -> Int {
        switch width {
        case ..<860: return 1
        case ..<1220: return 2
        default: return 3
        }
    }

    private func specRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .scaledFont(.caption, weight: .medium)
        }
    }

    private var healthColor: Color {
        guard let hp = viewModel.batteryStatus?.healthPercent else { return .secondary }
        switch hp {
        case ..<70: return .red
        case ..<85: return .yellow
        default: return .green
        }
    }

    private var tempColor: Color {
        guard let temp = viewModel.batteryStatus?.temperature else { return .secondary }
        switch temp {
        case ..<35: return .green
        case ..<40: return .yellow
        default: return .red
        }
    }

    private func temperatureLabel(_ temp: Double) -> String {
        switch temp {
        case ..<35: return "Normal"
        case ..<40: return "Warm"
        default: return "Hot"
        }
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
        let h = minutes / 60
        let m = minutes % 60
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m) min"
    }
}

private struct DashboardStatusPill: View {
    let title: String
    let tint: Color

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(tint)
                .frame(width: 7, height: 7)
                .shadow(color: tint.opacity(0.35), radius: 6)

            Text(title)
                .scaledFont(.caption, weight: .medium)
        }
        .foregroundStyle(.primary.opacity(0.76))
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(
            Capsule()
                .fill(.white.opacity(0.08))
        )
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
