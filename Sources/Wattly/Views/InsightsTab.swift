import SwiftUI
import Charts
import WattlyKit

/// Battery insights tab showing health trends and cycle data with interactive charts.
struct InsightsTab: View {
    @State private var samples: [BatterySample] = []
    @State private var healthDelta30: Double?
    @State private var healthDelta90: Double?
    @State private var cyclesDelta30: Int?
    @State private var avgDailyLoss: Double?
    @State private var selectedRange: DateRange = .threeMonths
    @State private var sessions: [ChargeSession] = []

    var body: some View {
        ScrollView {
            if samples.count < 2 {
                emptyState
            } else {
                VStack(spacing: 16) {
                    HStack {
                        dateRangePicker
                        Spacer()
                        if isSparseData {
                            sparseDataBanner
                        }
                    }

                    // Two cards per row when there is room; one per row in a
                    // narrow window.
                    ViewThatFits(in: .horizontal) {
                        VStack(spacing: 16) {
                            cardRow(healthTrendCard, cycleCountCard)
                            cardRow(capacityCard, summaryCard)
                        }
                        .frame(minWidth: 760)

                        VStack(spacing: 16) {
                            healthTrendCard
                            cycleCountCard
                            capacityCard
                            summaryCard
                        }
                    }
                    if !sessions.isEmpty {
                        chargeSessionsCard
                    }
                }
                .padding()
            }
        }
        .onAppear { refreshData() }
    }

    // MARK: - Date Range

    private enum DateRange: String, CaseIterable {
        case oneMonth = "1M"
        case threeMonths = "3M"
        case sixMonths = "6M"
        case oneYear = "1Y"
        case all = "All"

        var days: Int? {
            switch self {
            case .oneMonth: return 30
            case .threeMonths: return 90
            case .sixMonths: return 180
            case .oneYear: return 365
            case .all: return nil
            }
        }
    }

    private var filteredSamples: [BatterySample] {
        guard let days = selectedRange.days else { return samples }
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        return samples.filter { $0.date >= cutoff }
    }

    private var dateRangePicker: some View {
        PillSegmentedPicker(
            selection: $selectedRange,
            options: DateRange.allCases,
            label: \.rawValue
        )
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(lucide: Lucide.trendingUp, pointSize: 36)
                .foregroundStyle(.quaternary)
            Text("Not enough data yet")
                .scaledFont(.headline, weight: .medium)
                .foregroundStyle(.secondary)
            Text("Insights will appear after a few days of battery monitoring.")
                .scaledFont(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(40)
    }

    // MARK: - Health Trend Chart

    private var healthTrendCard: some View {
        chartCard(title: "Health Trend", icon: Image(lucide: Lucide.heartPulse), iconColor: .secondary,
                  enoughData: Set(filteredSamples.map { Calendar.current.startOfDay(for: $0.date) }).count >= 2) {
            let data = filteredSamples
            let minHealth = (data.map(\.healthPercent).min() ?? 90) - 0.5
            let maxHealth = (data.map(\.healthPercent).max() ?? 100) + 0.5

            Chart(data, id: \.date) { sample in
                // Fill from the bottom of the visible range, not from 0%,
                // so the area stays inside the plot without clipping.
                AreaMark(
                    x: .value("Date", sample.date),
                    yStart: .value("Base", minHealth),
                    yEnd: .value("Health", sample.healthPercent)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(
                    LinearGradient(
                        colors: [Brand.accent.opacity(0.32), Brand.accent.opacity(0.02)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                LineMark(
                    x: .value("Date", sample.date),
                    y: .value("Health", sample.healthPercent)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(Brand.greenBright)
                .lineStyle(StrokeStyle(lineWidth: 2))
            }
            .chartYScale(domain: minHealth...maxHealth)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine().foregroundStyle(Color.primary.opacity(0.07))
                    AxisValueLabel(horizontalSpacing: 10) {
                        if let v = value.as(Double.self) {
                            Text(String(format: maxHealth - minHealth < 4 ? "%.1f%%" : "%.0f%%", v))
                        }
                    }
                }
            }
            .chartXAxis {
                dateAxis
            }
            .frame(height: 170)
        }
    }

    // MARK: - Cycle Count Chart

    private var cycleCountCard: some View {
        chartCard(title: "Cycle Count", icon: Image(lucide: Lucide.rotateCcw), iconColor: .secondary,
                  enoughData: Set(filteredSamples.map { Calendar.current.startOfDay(for: $0.date) }).count >= 2) {
            let data = filteredSamples
            let cycles = data.map(\.cycleCount)
            let minCycle = max((cycles.min() ?? 0) - 1, 0)
            let maxCycle = max((cycles.max() ?? 1) + 1, minCycle + 2)

            Chart(data, id: \.date) { sample in
                LineMark(
                    x: .value("Date", sample.date),
                    y: .value("Cycles", sample.cycleCount)
                )
                .interpolationMethod(.stepEnd)
                .foregroundStyle(Brand.greenBright)
                .lineStyle(StrokeStyle(lineWidth: 2))
            }
            .chartYScale(domain: minCycle...maxCycle)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine().foregroundStyle(Color.primary.opacity(0.07))
                    AxisValueLabel(horizontalSpacing: 10) {
                        if let v = value.as(Int.self) {
                            Text("\(v)")
                        }
                    }
                }
            }
            .chartXAxis {
                dateAxis
            }
            .frame(height: 170)
        }
    }

    // MARK: - Capacity Chart

    private var capacityCard: some View {
        chartCard(title: "Capacity", icon: Image(lucide: Lucide.gauge), iconColor: .secondary,
                  enoughData: Set(filteredSamples.map { Calendar.current.startOfDay(for: $0.date) }).count >= 2) {
            let data = filteredSamples
            let designCap = data.first?.designCapacity ?? 0
            let capacities = data.map(\.maxCapacity)
            let minCap = max((capacities.min() ?? 0) - 100, 0)
            let maxCap = max((capacities.max() ?? 0) + 100, designCap > 0 ? designCap + 100 : 0, minCap + 200)

            // The design-capacity note is a legend above the plot, not an
            // annotation: on the left it covered the axis labels, on the
            // right it ran past the edge.
            if designCap > 0 {
                HStack(spacing: 6) {
                    Spacer()
                    Rectangle()
                        .fill(.orange.opacity(0.7))
                        .frame(width: 14, height: 1.5)
                    Text("Design: \(designCap) mAh")
                        .scaledFont(.caption2, weight: .medium, monospacedDigit: true)
                        .foregroundStyle(.orange)
                }
            }

            Chart {
                ForEach(data, id: \.date) { sample in
                    LineMark(
                        x: .value("Date", sample.date),
                        y: .value("Max Capacity", sample.maxCapacity)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Brand.greenBright)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                }

                if designCap > 0 {
                    RuleMark(y: .value("Design", designCap))
                        .foregroundStyle(.orange.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [6, 3]))
                }
            }
            .chartYScale(domain: minCap...maxCap)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine().foregroundStyle(Color.primary.opacity(0.07))
                    AxisValueLabel(horizontalSpacing: 10) {
                        if let v = value.as(Int.self) {
                            Text("\(v)")
                        }
                    }
                }
            }
            .chartXAxis {
                dateAxis
            }
            .frame(height: 170)
        }
    }

    // MARK: - Summary Card

    private var summaryCard: some View {
        chartCard(title: "Summary", icon: Image(lucide: Lucide.fileText), iconColor: .secondary) {
            VStack(alignment: .leading, spacing: 8) {
                if let delta30 = healthDelta30 {
                    summaryRow(
                        label: "Health change (30d)",
                        value: String(format: "%+.2f%%", delta30),
                        color: delta30 < 0 ? .red : .green
                    )
                }
                if let delta90 = healthDelta90 {
                    summaryRow(
                        label: "Health change (90d)",
                        value: String(format: "%+.2f%%", delta90),
                        color: delta90 < 0 ? .red : .green
                    )
                }
                if let cycles = cyclesDelta30 {
                    summaryRow(
                        label: "Cycles in last 30d",
                        value: "+\(cycles)",
                        color: .primary
                    )
                }
                if let loss = avgDailyLoss, loss > 0 {
                    let monthlyLoss = loss * 30
                    let yearlyLoss = loss * 365
                    Divider()
                    summaryRow(label: "Est. monthly loss", value: String(format: "%.2f%%", monthlyLoss), color: .secondary)
                    summaryRow(label: "Est. yearly loss", value: String(format: "%.1f%%", yearlyLoss), color: .secondary)
                    Text("Based on observed data. Actual degradation varies.")
                        .scaledFont(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private func summaryRow(label: String, value: String, color: Color) -> some View {
        HStack {
            Text(localized: label)
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .scaledFont(.caption, monospacedDigit: true)
                .foregroundStyle(color)
        }
    }

    // MARK: - Charge Sessions

    private var chargeSessionsCard: some View {
        chartCard(title: "Recent Charge Sessions", icon: Image(systemName: "battery.100percent.bolt"), iconColor: .teal) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(sessions) { session in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(sessionDuration(session.duration))
                                .scaledFont(.caption, weight: .semibold, monospacedDigit: true)
                            Text("\(session.startPercent)\u{2192}\(session.endPercent)%")
                                .scaledFont(.caption, monospacedDigit: true)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(session.start, format: .dateTime.month(.abbreviated).day().hour().minute())
                                .scaledFont(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        HStack(spacing: 10) {
                            if session.avgWatts > 0 {
                                Label(String(format: "avg %.0fW", session.avgWatts), systemImage: "bolt.fill")
                                    .scaledFont(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            if session.maxTemp > 0 {
                                Label(sessionTempRange(session), systemImage: "thermometer.medium")
                                    .scaledFont(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    if session.id != sessions.last?.id {
                        Divider()
                    }
                }
            }
        }
    }

    private func sessionDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }

    private func sessionTempRange(_ session: ChargeSession) -> String {
        if session.minTemp > 0, session.minTemp < session.maxTemp {
            return String(format: "%.0f\u{2013}%.0f\u{00B0}C", session.minTemp, session.maxTemp)
        }
        return String(format: "%.0f\u{00B0}C", session.maxTemp)
    }

    // MARK: - Sparse Data

    private var isSparseData: Bool {
        let data = filteredSamples
        guard let first = data.first?.date, let last = data.last?.date else { return true }
        let days = Calendar.current.dateComponents([.day], from: first, to: last).day ?? 0
        return days < 3
    }

    private var sparseDataBanner: some View {
        HStack(spacing: 6) {
            ProgressView()
                .controlSize(.small)
            Text("Collecting data\u{2026}")
                .scaledFont(.caption, weight: .medium)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }

    // MARK: - Card Container

    private func chartCard<Content: View>(
        title: String,
        icon: Image,
        iconColor: Color,
        enoughData: Bool = true,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(icon: icon, title: title, iconColor: iconColor, iconSize: 28)
            if enoughData {
                // Extra room on both sides: axis labels and the line's ends
                // sat on the card edge with the card's own 16 pt alone.
                VStack(alignment: .leading, spacing: 12) { content() }
                    .padding(.leading, 20).padding(.trailing, 12)
            } else {
                // One day of history draws a flat line that looks like a
                // finding; say there isn't enough yet instead.
                VStack(spacing: 6) {
                    Image(systemName: "chart.xyaxis.line")
                        .scaledFont(.title3)
                        .foregroundStyle(.tertiary)
                    Text("Needs a few days of history. Wattly records one point a day.")
                        .scaledFont(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassCard(.standard)
    }

    /// Two cards side by side, stretched to the taller one's height.
    private func cardRow<A: View, B: View>(_ a: A, _ b: B) -> some View {
        HStack(alignment: .top, spacing: 16) {
            a
            b
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Dates on the x axis. Under two days of history every tick is the same
    /// day, so show day + 24-hour time there; otherwise month and day.
    private var dateAxis: some AxisContent {
        let dates = filteredSamples.map(\.date)
        let span = (dates.max() ?? .now).timeIntervalSince(dates.min() ?? .now)
        return AxisMarks(values: .automatic(desiredCount: 4)) { _ in
            if span < 2 * 86_400 {
                AxisValueLabel(format: Date.VerbatimFormatStyle(
                    format: "\(month: .defaultDigits)/\(day: .defaultDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
                    timeZone: .current, calendar: .current), collisionResolution: .greedy)
            } else {
                AxisValueLabel(format: .dateTime.month(.abbreviated).day(), collisionResolution: .greedy)
            }
        }
    }

    // MARK: - Data

    private func refreshData() {
        let history = BatteryHistory.shared
        samples = history.allSamples
        healthDelta30 = history.healthDelta(days: 30)
        healthDelta90 = history.healthDelta(days: 90)
        cyclesDelta30 = history.cyclesDelta(days: 30)
        avgDailyLoss = history.averageDailyHealthLoss()
        sessions = ChargeSessionLog.shared.recentSessions(count: 10)
    }
}
