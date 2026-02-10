import SwiftUI
import AidenteKit

/// Battery insights preferences tab showing health trends and cycle data.
struct InsightsTab: View {
    @State private var samples: [BatterySample] = []
    @State private var healthDelta30: Double?
    @State private var healthDelta90: Double?
    @State private var cyclesDelta30: Int?
    @State private var avgDailyLoss: Double?

    var body: some View {
        Form {
            Section("Health Trend") {
                if let delta30 = healthDelta30 {
                    HStack {
                        Text("Last 30 days")
                        Spacer()
                        Text(String(format: "%+.2f%%", delta30))
                            .foregroundStyle(delta30 < 0 ? .red : .green)
                            .monospacedDigit()
                    }
                }
                if let delta90 = healthDelta90 {
                    HStack {
                        Text("Last 90 days")
                        Spacer()
                        Text(String(format: "%+.2f%%", delta90))
                            .foregroundStyle(delta90 < 0 ? .red : .green)
                            .monospacedDigit()
                    }
                }
                if healthDelta30 == nil && healthDelta90 == nil {
                    Text("Not enough data yet. Check back after a few days.")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Cycle Count") {
                if let cycles = cyclesDelta30 {
                    HStack {
                        Text("Cycles in last 30 days")
                        Spacer()
                        Text("+\(cycles)")
                            .monospacedDigit()
                    }
                }
                if let loss = avgDailyLoss, loss > 0 {
                    HStack {
                        Text("Avg. daily health loss")
                        Spacer()
                        Text(String(format: "%.4f%%", loss))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Capacity History") {
                if samples.isEmpty {
                    Text("No recorded samples yet.")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    let recentSamples = Array(samples.suffix(7))
                    ForEach(recentSamples, id: \.date) { sample in
                        HStack {
                            Text(sample.date, style: .date)
                                .scaledFont(.caption)
                            Spacer()
                            Text("\(sample.maxCapacity) / \(sample.designCapacity) mAh")
                                .scaledFont(.caption, monospacedDigit: true)
                                .foregroundStyle(.secondary)
                            Text(String(format: "%.1f%%", sample.healthPercent))
                                .scaledFont(.caption, monospacedDigit: true)
                                .frame(width: 55, alignment: .trailing)
                        }
                    }
                }
            }

            Section("Degradation Estimate") {
                if let loss = avgDailyLoss, loss > 0 {
                    let monthlyLoss = loss * 30
                    let yearlyLoss = loss * 365
                    HStack {
                        Text("Est. monthly loss")
                        Spacer()
                        Text(String(format: "%.2f%%", monthlyLoss))
                            .monospacedDigit()
                    }
                    HStack {
                        Text("Est. yearly loss")
                        Spacer()
                        Text(String(format: "%.1f%%", yearlyLoss))
                            .monospacedDigit()
                    }
                    Text("Based on observed data. Actual degradation varies.")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Insufficient data for degradation estimates.")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .padding()
        .onAppear { refreshData() }
    }

    private func refreshData() {
        let history = BatteryHistory.shared
        samples = history.allSamples
        healthDelta30 = history.healthDelta(days: 30)
        healthDelta90 = history.healthDelta(days: 90)
        cyclesDelta30 = history.cyclesDelta(days: 30)
        avgDailyLoss = history.averageDailyHealthLoss()
    }
}
