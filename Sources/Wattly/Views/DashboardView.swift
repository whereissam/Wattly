import SwiftUI
import Charts
import WattlyKit
import BatteryKit

/// Card-based dashboard showing all battery metrics at a glance.
struct DashboardView: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var isPresented = false
    @AppStorage("dashboardHistoryRange") private var range: HistoryRange = .sixHours

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 900

            ZStack {
                dashboardBackground
                    .ignoresSafeArea()

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        // Row 1: three spec sheets, equal height.
                        if wide {
                            HStack(alignment: .top, spacing: 14) {
                                batterySpecsCard.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                                healthCard.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                                powerAdapterCard.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        } else {
                            VStack(spacing: 14) {
                                HStack(alignment: .top, spacing: 14) {
                                    batterySpecsCard.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                                    healthCard.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                                }
                                .fixedSize(horizontal: false, vertical: true)
                                powerAdapterCard
                            }
                        }

                        HStack {
                            Spacer()
                            PillSegmentedPicker(selection: $range, options: HistoryRange.allCases,
                                                label: { $0.label })
                        }
                        .padding(.bottom, -8)

                        // Row 2+: two chart columns, power flow on the right.
                        if wide {
                            HStack(alignment: .top, spacing: 18) {
                                VStack(spacing: 18) {
                                    levelChartCard
                                    cyclesChartCard
                                }
                                VStack(spacing: 18) {
                                    temperatureChartCard
                                    capacityChartCard
                                }
                                VStack(spacing: 18) {
                                    powerFlowColumn
                                    powerChartCard
                                }
                                .frame(width: min(300, proxy.size.width * 0.27))
                            }
                        } else {
                            VStack(spacing: 18) {
                                HStack(alignment: .top, spacing: 18) { levelChartCard; temperatureChartCard }
                                HStack(alignment: .top, spacing: 18) { powerFlowColumn; powerChartCard }
                                HStack(alignment: .top, spacing: 18) { cyclesChartCard; capacityChartCard }
                            }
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
                withAnimation(.smooth(duration: 0.6)) {
                    isPresented = true
                }
            }
        }
    }

    /// Same header + box as the charts beside it, so both rows line up.
    private var powerFlowColumn: some View {
        let flow = viewModel.powerFlow
        let watts = flow.map { $0.systemWattsKnown ? $0.systemWatts : max($0.batteryWatts, $0.adapterWatts) }
        return chartCard(title: "Power Flow",
                         // "—" until there is a reading, not a 0.0 W that contradicts "measuring".
                         value: watts.flatMap { $0 > 0.05 ? String(format: "%.1f W", $0) : nil } ?? "—",
                         detail: flow.map(flowState),
                         icon: "bolt.horizontal") {
            if let flow {
                PowerSankeyView(data: flow, compact: true)
            } else {
                collectingPlaceholder
            }
        }
    }

    /// A few words for the header; the diagram says the rest.
    private func flowState(_ flow: PowerFlowData) -> String {
        switch flow.direction {
        case .charging: return String(localized: "Charging")
        case .supplementing: return String(localized: "Adapter + battery")
        case .discharging:
            return flow.adapterRatedWatts != nil ? String(localized: "Draining to limit") : String(localized: "On battery")
        case .idle: return String(localized: "On adapter")
        }
    }

    // MARK: - Spec sheets

    private var batterySpecsCard: some View {
        MetricCard(title: "Battery Specs", icon: Image(systemName: "bolt.fill"), iconColor: .secondary, fillsHeight: true) {
            VStack(alignment: .leading, spacing: 7) {
                if let status = viewModel.batteryStatus {
                    specRow("Current", String(format: "%.2f A", status.amperage / 1000))
                    specRow("Voltage", String(format: "%.2f V", status.voltage))
                    specRow("Power", String(format: "%.2f W", status.voltage * status.amperage / 1000))
                    if let flow = viewModel.powerFlow, flow.systemWattsKnown {
                        specRow("System load", String(format: "%.1f W", flow.systemWatts))
                    }
                    specRow("Battery charge", "\(status.maxCapacity * status.currentPercent / 100) mAh")
                    specRow(timeLabel, timeValue)
                    specRow("Low Power Mode",
                            ProcessInfo.processInfo.isLowPowerModeEnabled ? "On" : "Off")
                } else {
                    Text("Reading battery…").scaledFont(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var healthCard: some View {
        MetricCard(title: "Battery Health", icon: Image(lucide: Lucide.heartPulse), iconColor: .secondary, fillsHeight: true) {
            VStack(alignment: .leading, spacing: 7) {
                if let status = viewModel.batteryStatus {
                    specRow("Design capacity", "\(status.designCapacity) mAh")
                    specRow("Maximum capacity", "\(status.maxCapacity) mAh")
                    specRow("Health", String(format: "%.1f%%", status.healthPercent))
                    specRow("Cycle count", "\(status.cycleCount)")
                    if let mfg = status.manufactureDate {
                        specRow("Manufactured", mfg.formatted(date: .abbreviated, time: .omitted))
                    }
                    if let age = viewModel.batteryAge {
                        specRow("Battery Age", age)
                    }
                }
                specRow("Model", viewModel.hardwareInfo?.modelIdentifier ?? "Unknown")
                specRow("Chip", viewModel.hardwareInfo?.chipName ?? "Unknown")
            }
        }
    }

    private var powerAdapterCard: some View {
        MetricCard(title: "Power Adapter", icon: Image(systemName: "powerplug.fill"), iconColor: .secondary, fillsHeight: true) {
            VStack(alignment: .leading, spacing: 7) {
                if viewModel.isAdapterPluggedIn, let status = viewModel.batteryStatus {
                    specRow("State", viewModel.controlState?.isDischarging == true
                            ? "Plugged in, paused" : "Supplying power")
                    if let name = status.adapterName?.trimmingCharacters(in: .whitespaces), !name.isEmpty {
                        specRow("Name", name)
                    }
                    if let watts = status.adapterWatts {
                        specRow("Rated", String(format: "%.0f W", watts))
                    }
                    if let v = status.adapterVoltage {
                        specRow("Voltage", String(format: "%.1f V", v))
                    }
                    if let a = status.adapterAmperage {
                        specRow("Current", String(format: "%.2f A", a))
                    }
                } else {
                    specRow("State", "Not connected")
                }
            }
        }
    }

    private var timeLabel: String {
        if let ttf = viewModel.batteryStatus?.timeToFull, ttf > 0 { return "Time to full" }
        return "Time remaining"
    }

    private var timeValue: String {
        guard let status = viewModel.batteryStatus else { return "—" }
        if let ttf = status.timeToFull, ttf > 0 { return formatMinutes(ttf) }
        if let tte = status.timeToEmpty, tte > 0 { return formatMinutes(tte) }
        if viewModel.controlState?.isDischarging == true { return String(localized: "Draining to limit") }
        if status.isACConnected { return status.isCharging ? String(localized: "Calculating…") : String(localized: "Not charging") }
        return String(localized: "Calculating…")
    }

    // MARK: - History charts

    enum HistoryRange: String, CaseIterable, Identifiable {
        case hour, sixHours, day
        var id: String { rawValue }
        var label: String {
            switch self {
            case .hour: return "1 h"
            case .sixHours: return "6 h"
            case .day: return "24 h"
            }
        }
        var seconds: TimeInterval {
            switch self {
            case .hour: return 3600
            case .sixHours: return 6 * 3600
            case .day: return 24 * 3600
            }
        }
    }

    private var rangedSamples: [LiveSample] {
        let cutoff = Date().addingTimeInterval(-range.seconds)
        return viewModel.liveSamples.filter { $0.date >= cutoff }
    }

    private var levelChartCard: some View {
        chartCard(title: "Battery Level", value: "\(viewModel.batteryStatus?.currentPercent ?? 0) %",
                  detail: viewModel.chargeControlEnabled ? String(localized: "Limit \(viewModel.chargeLimitPercent)%") : nil,
                  secondTitle: LocalizedStringKey(timeLabel), secondValue: timeValue,
                  icon: viewModel.batteryStatus?.isCharging == true ? "battery.100percent.bolt" : "battery.100percent") {
            let samples = rangedSamples
            if samples.count >= 2 {
                Chart {
                    ForEach(samples, id: \.date) { s in
                        AreaMark(x: .value("Time", s.date), y: .value("Level", s.percent))
                            .foregroundStyle(areaFill)
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Time", s.date), y: .value("Level", s.percent))
                            .foregroundStyle(Brand.greenBright)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                            .interpolationMethod(.monotone)
                    }
                    if viewModel.chargeControlEnabled {
                        RuleMark(y: .value("Limit", viewModel.chargeLimitPercent))
                            .foregroundStyle(Color.orange.opacity(0.8))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    }
                }
                .chartYScale(domain: 0...100)
                .chartYAxis { percentAxis([0, 50, 100]) }
                .chartXAxis { timeAxis }
            } else {
                collectingPlaceholder
            }
        }
    }

    private var temperatureChartCard: some View {
        chartCard(title: "Battery Temperature", value: heroTemperatureValue,
                  detail: viewModel.batteryStatus.map { temperatureLabel($0.temperature) },
                  icon: "thermometer.medium") {
            let samples = rangedSamples.filter { $0.temperature > 0 }
            if samples.count >= 2 {
                let temps = samples.map(\.temperature)
                let lo = floor((temps.min() ?? 20) - 2), hi = ceil((temps.max() ?? 40) + 2)
                Chart(samples, id: \.date) { s in
                    LineMark(x: .value("Time", s.date), y: .value("°C", s.temperature))
                        .foregroundStyle(Brand.greenBright)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                        .interpolationMethod(.monotone)
                }
                .chartYScale(domain: lo...hi)
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { v in
                        AxisGridLine().foregroundStyle(Color.primary.opacity(0.07))
                        AxisValueLabel { if let d = v.as(Double.self) { Text("\(Int(d))°") } }
                    }
                }
                .chartXAxis { timeAxis }
            } else {
                collectingPlaceholder
            }
        }
    }

    private var powerChartCard: some View {
        let flow = viewModel.powerFlow
        let value = (flow?.systemWattsKnown == true) ? String(format: "%.1f W", flow!.systemWatts) : "—"
        return chartCard(title: "Power Consumption", value: value,
                         detail: flow?.systemWattsKnown == true ? nil : String(localized: "Not measurable on the adapter"),
                         icon: "gauge.with.dots.needle.33percent") {
            let samples = rangedSamples.compactMap { s in s.watts.map { (s.date, $0) } }
            if samples.count >= 2 {
                let avg = samples.map(\.1).reduce(0, +) / Double(samples.count)
                Chart {
                    ForEach(samples, id: \.0) { s in
                        AreaMark(x: .value("Time", s.0), y: .value("W", s.1))
                            .foregroundStyle(areaFill)
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Time", s.0), y: .value("W", s.1))
                            .foregroundStyle(Brand.greenBright)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                            .interpolationMethod(.monotone)
                    }
                    // On top of the line, with a solid label, so it stays readable.
                    RuleMark(y: .value("Average", avg))
                        .foregroundStyle(Color.orange)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        .zIndex(10)
                        .annotation(position: .top, alignment: .leading, spacing: 3) {
                            Text(String(format: String(localized: "avg %.1f W"), avg))
                                .scaledFont(.caption2, weight: .semibold, monospacedDigit: true)
                                .foregroundStyle(.orange)
                                .fixedSize()
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color(nsColor: .windowBackgroundColor).opacity(0.92)))
                        }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { v in
                        AxisGridLine().foregroundStyle(Color.primary.opacity(0.07))
                        AxisValueLabel { if let d = v.as(Double.self) { Text("\(Int(d)) W") } }
                    }
                }
                .chartXAxis { timeAxis }
            } else {
                collectingPlaceholder
            }
        }
    }

    private var capacityChartCard: some View {
        chartCard(title: "Maximum Capacity",
                  value: viewModel.batteryStatus.map { String(format: "%.1f%%", $0.healthPercent) } ?? "--",
                  detail: viewModel.batteryStatus.map { "\($0.maxCapacity) / \($0.designCapacity) mAh" },
                  icon: "heart.fill") {
            let samples = BatteryHistory.shared.allSamples.suffix(90)
            if samples.count >= 2 {
                let values = samples.map(\.healthPercent)
                let lo = floor((values.min() ?? 80) - 1), hi = min(100, ceil((values.max() ?? 100) + 1))
                Chart(Array(samples), id: \.date) { s in
                    LineMark(x: .value("Day", s.date), y: .value("Health", s.healthPercent))
                        .foregroundStyle(Brand.greenBright)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                    PointMark(x: .value("Day", s.date), y: .value("Health", s.healthPercent))
                        .foregroundStyle(Brand.greenBright)
                        .symbolSize(14)
                }
                .chartYScale(domain: lo...hi)
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { v in
                        AxisGridLine().foregroundStyle(Color.primary.opacity(0.07))
                        AxisValueLabel { if let d = v.as(Double.self) { Text("\(Int(d))%") } }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    }
                }
            } else {
                collectingPlaceholder
            }
        }
    }

    private var cyclesChartCard: some View {
        chartCard(title: "Battery Cycles",
                  value: String(localized: "\(viewModel.batteryStatus?.cycleCount ?? 0) cycles"),
                  detail: BatteryHistory.shared.cyclesDelta(days: 30).map { String(localized: "+\($0) in 30 days") },
                  icon: "arrow.counterclockwise") {
            let samples = Array(BatteryHistory.shared.allSamples.suffix(90))
            if samples.count >= 2 {
                let lo = (samples.map(\.cycleCount).min() ?? 0) - 1
                let hi = (samples.map(\.cycleCount).max() ?? 1) + 1
                Chart(samples, id: \.date) { s in
                    AreaMark(x: .value("Day", s.date), yStart: .value("Base", lo), yEnd: .value("Cycles", s.cycleCount))
                        .foregroundStyle(areaFill)
                    LineMark(x: .value("Day", s.date), y: .value("Cycles", s.cycleCount))
                        .foregroundStyle(Brand.greenBright)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                }
                .chartYScale(domain: lo...hi)
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { v in
                        AxisGridLine().foregroundStyle(Color.primary.opacity(0.07))
                        AxisValueLabel { if let d = v.as(Int.self) { Text("\(d)") } }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    }
                }
            } else {
                collectingPlaceholder
            }
        }
    }

    /// AlDente-style: label and value on the page, chart in its own box.
    private func chartCard<ChartContent: View>(title: LocalizedStringKey, value: String, detail: String?,
                                               secondTitle: LocalizedStringKey? = nil, secondValue: String? = nil,
                                               icon: String? = nil,
                                               @ViewBuilder chart: () -> ChartContent) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 22) {
                headerValue(title, value)
                if let secondTitle, let secondValue {
                    headerValue(secondTitle, secondValue)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 4) {
                    if let icon {
                        Image(systemName: icon)
                            .scaledFont(.callout)
                            .foregroundStyle(.secondary)
                    }
                    if let detail {
                        Text(localized: detail)
                            .scaledFont(.caption, monospacedDigit: true)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 4)

            chart()
                .padding(.horizontal, 10)
                .padding(.vertical, 12)
                .frame(height: 170)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func headerValue(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .scaledFont(.caption, weight: .medium)
                .foregroundStyle(.secondary)
            Text(value)
                .scaledFont(size: 19, weight: .semibold, design: .rounded, monospacedDigit: true)
                .contentTransition(.numericText())
                .lineLimit(1)
        }
    }

    private var areaFill: LinearGradient {
        LinearGradient(colors: [Brand.accent.opacity(0.32), Brand.accent.opacity(0.02)],
                       startPoint: .top, endPoint: .bottom)
    }

    private func percentAxis(_ values: [Int]) -> some AxisContent {
        AxisMarks(position: .leading, values: values) { v in
            AxisGridLine().foregroundStyle(Color.primary.opacity(0.07))
            AxisValueLabel { if let d = v.as(Int.self) { Text("\(d)%") } }
        }
    }

    private var timeAxis: some AxisContent {
        // 24-hour "14:16": no "下午" / "PM" eating the width in narrow charts.
        AxisMarks(values: .automatic(desiredCount: 3)) { _ in
            AxisValueLabel(format: Date.VerbatimFormatStyle(
                format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
                timeZone: .current, calendar: .current), collisionResolution: .greedy)
        }
    }

    private var collectingPlaceholder: some View {
        VStack(spacing: 6) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .scaledFont(.title3)
                .foregroundStyle(.tertiary)
            Text("Collecting data — a reading every minute")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
                .lineLimit(1)
                .fixedSize()   // never break "100%" across lines; the summary wraps instead

            VStack(alignment: .leading, spacing: 6) {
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
               viewModel.isAdapterPluggedIn {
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
        if viewModel.controlState?.isDischarging == true {
            return "Plugged in, but running on battery until it drops to your limit."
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
            Text(localized: value)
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
        if viewModel.controlState?.isDischarging == true {
            return "Draining to limit"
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
