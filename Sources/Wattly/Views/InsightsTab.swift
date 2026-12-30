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

                    healthTrendCard
                    cycleCountCard
                    capacityCard
                    summaryCard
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
        chartCard(title: "Health Trend", icon: Image(lucide: Lucide.heartPulse), iconColor: .green) {
            let data = filteredSamples
            let minHealth = (data.map(\.healthPercent).min() ?? 90) - 0.5
            let maxHealth = (data.map(\.healthPercent).max() ?? 100) + 0.5

            Chart(data, id: \.date) { sample in
                AreaMark(
                    x: .value("Date", sample.date),
                    y: .value("Health", sample.healthPercent)
                )
                .interpolationMethod(.catmullRom)
                .foregroundStyle(
                    LinearGradient(
                        colors: [.green.opacity(0.3), .green.opacity(0.05)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                LineMark(
                    x: .value("Date", sample.date),
                    y: .value("Health", sample.healthPercent)
                )
                .interpolationMethod(.catmullRom)
                .foregroundStyle(.green)
                .lineStyle(StrokeStyle(lineWidth: 2))
            }
            .chartYScale(domain: minHealth...maxHealth)
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [4]))
                        .foregroundStyle(.quaternary)
                    AxisValueLabel {
                        if let v = value.as(Double.self) {
                            Text(String(format: "%.1f%%", v))
                                .scaledFont(size: 9, design: .monospaced)
                                .fixedSize()
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [4]))
                        .foregroundStyle(.quaternary)
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                }
            }
            .frame(height: 160)
            // Clip only the plot (curves can overshoot); clipping the whole chart cut off axis labels.
            .chartPlotStyle { $0.clipped() }
        }
    }

    // MARK: - Cycle Count Chart

    private var cycleCountCard: some View {
        chartCard(title: "Cycle Count", icon: Image(lucide: Lucide.rotateCcw), iconColor: .blue) {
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
                .foregroundStyle(Brand.accent)
                .lineStyle(StrokeStyle(lineWidth: 2))
            }
            .chartYScale(domain: minCycle...maxCycle)
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [4]))
                        .foregroundStyle(.quaternary)
                    AxisValueLabel {
                        if let v = value.as(Int.self) {
                            Text("\(v)")
                                .scaledFont(size: 9, design: .monospaced)
                                .fixedSize()
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [4]))
                        .foregroundStyle(.quaternary)
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                }
            }
            .frame(height: 140)
            // Clip only the plot (curves can overshoot); clipping the whole chart cut off axis labels.
            .chartPlotStyle { $0.clipped() }
        }
    }

    // MARK: - Capacity Chart

    private var capacityCard: some View {
        chartCard(title: "Capacity", icon: Image(lucide: Lucide.gauge), iconColor: .purple) {
            let data = filteredSamples
            let designCap = data.first?.designCapacity ?? 0
            let capacities = data.map(\.maxCapacity)
            let minCap = max((capacities.min() ?? 0) - 100, 0)
            let maxCap = max((capacities.max() ?? 0) + 100, designCap > 0 ? designCap + 100 : 0, minCap + 200)

            Chart {
                ForEach(data, id: \.date) { sample in
                    LineMark(
                        x: .value("Date", sample.date),
                        y: .value("Max Capacity", sample.maxCapacity)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(.purple)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                }

                if designCap > 0 {
                    RuleMark(y: .value("Design", designCap))
                        .foregroundStyle(.orange.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [6, 3]))
                        .annotation(position: .top, alignment: .trailing) {
                            Text("Design: \(designCap) mAh")
                                .scaledFont(size: 8, design: .monospaced)
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 4)
                        }
                }
            }
            .chartYScale(domain: minCap...maxCap)
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [4]))
                        .foregroundStyle(.quaternary)
                    AxisValueLabel {
                        if let v = value.as(Int.self) {
                            Text("\(v)")
                                .scaledFont(size: 9, design: .monospaced)
                                .fixedSize()
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [4]))
                        .foregroundStyle(.quaternary)
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                }
            }
            .frame(height: 140)
            // Clip only the plot (curves can overshoot); clipping the whole chart cut off axis labels.
            .chartPlotStyle { $0.clipped() }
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
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(icon: icon, title: title, iconColor: iconColor, iconSize: 28)
            content()
        }
        .glassCard(.standard, tint: iconColor)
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
