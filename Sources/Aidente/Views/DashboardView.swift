import SwiftUI
import Charts
import AidenteKit
import BatteryKit
import LucideIcons

/// Card-based dashboard showing all battery metrics at a glance.
struct DashboardView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            MasonryLayout(columns: 3, spacing: 16) {
                batterySpecsCard
                healthCard
                powerAdapterCard

                batteryLevelCard
                timeRemainingCard
                cyclesCard

                if let status = viewModel.batteryStatus {
                    powerFlowCard(status)
                }
                temperatureCard
                powerConsumptionCard

                lastCalibrationCard
                maximumCapacityCard
                chargeStatusCard
            }
            .padding(20)
        }
        .navigationTitle("Dashboard")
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
                Text(viewModel.batteryStatus.map {
                    String(format: "%.1f%%", $0.healthPercent)
                } ?? "--")
                    .scaledFont(size: 32, weight: .medium, design: .rounded)
                    .monospacedDigit()

                if let status = viewModel.batteryStatus {
                    ProgressView(value: min(status.healthPercent, 100), total: 100)
                        .tint(healthColor)
                        .scaleEffect(y: 1.5)
                        .padding(.vertical, 2)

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
                        Text(String(format: "%.0fW", watts))
                            .scaledFont(size: 32, weight: .medium, design: .rounded)
                            .monospacedDigit()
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
                Text("\(viewModel.batteryStatus?.currentPercent ?? 0)%")
                    .scaledFont(size: 32, weight: .medium, design: .rounded)
                    .monospacedDigit()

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
                    Text(formatMinutes(ttf))
                        .scaledFont(size: 32, weight: .medium, design: .rounded)
                        .monospacedDigit()
                    Text("until full")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                } else if let tte = viewModel.batteryStatus?.timeToEmpty, tte > 0 {
                    Text(formatMinutes(tte))
                        .scaledFont(size: 32, weight: .medium, design: .rounded)
                        .monospacedDigit()
                    Text("until empty")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("--")
                        .scaledFont(size: 32, weight: .medium, design: .rounded)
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
                Text("\(viewModel.batteryStatus?.cycleCount ?? 0)")
                    .scaledFont(size: 32, weight: .medium, design: .rounded)
                    .monospacedDigit()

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
                    Text(String(format: "%.1f\u{00B0}C", temp))
                        .scaledFont(size: 32, weight: .medium, design: .rounded)
                        .monospacedDigit()

                    Text(temperatureLabel(temp))
                        .scaledFont(.caption)
                        .foregroundStyle(tempColor)
                } else {
                    Text("--")
                        .scaledFont(size: 32, weight: .medium, design: .rounded)
                }
            }
        }
    }

    private var powerConsumptionCard: some View {
        MetricCard(title: "Power Consumption", icon: Image(lucide: Lucide.gauge), iconColor: .orange) {
            VStack(alignment: .leading, spacing: 4) {
                if let status = viewModel.batteryStatus {
                    let flow = PowerFlowData.from(status)
                    Text(String(format: "%.1f W", flow.systemWatts))
                        .scaledFont(size: 32, weight: .medium, design: .rounded)
                        .monospacedDigit()

                    Text("System draw")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)

                    Text(String(format: "%.2fV / %.0f mA", status.voltage, status.amperage))
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("-- W")
                        .scaledFont(size: 32, weight: .medium, design: .rounded)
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
                    Text("\(status.maxCapacity) mAh")
                        .scaledFont(size: 32, weight: .medium, design: .rounded)
                        .monospacedDigit()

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
