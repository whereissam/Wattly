import SwiftUI
import Charts
import WidgetKit
import AidenteKit

struct MediumHealthView: View {
    let entry: BatteryEntry

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Battery Health", systemImage: "heart.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let status = entry.status {
                    Text(String(format: "%.1f%%", status.healthPercent))
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                } else {
                    Text("--%")
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .foregroundStyle(.secondary)
                }

                if let delta = entry.healthDelta30 {
                    Text(String(format: "%+.2f%% / 30d", delta))
                        .font(.caption2)
                        .foregroundStyle(delta < 0 ? .red : delta > 0 ? .green : .secondary)
                }

                if let cycles = entry.cyclesDelta30 {
                    Text(String(format: "%+d cycles / 30d", cycles))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            healthSparkline
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 4)
        .containerBackground(.fill.tertiary, for: .widget)
    }

    @ViewBuilder
    private var healthSparkline: some View {
        let samples = entry.samples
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
        } else {
            Text("Not enough data")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
