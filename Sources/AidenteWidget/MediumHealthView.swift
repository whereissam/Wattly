import SwiftUI
import Charts
import WidgetKit
import AidenteKit

struct MediumHealthView: View {
    let entry: BatteryEntry

    var body: some View {
        HStack(spacing: 16) {
            // Left: health info
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.pink.opacity(0.7))
                    Text("BATTERY HEALTH")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .tracking(0.5)
                }

                Spacer().frame(height: 6)

                if let status = entry.status {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(String(format: "%.1f", status.healthPercent))
                            .font(.system(size: 32, weight: .bold))
                            .monospacedDigit()
                        Text("%")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    Spacer().frame(height: 4)

                    // Capacity bar
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(healthColor.opacity(0.15))
                            RoundedRectangle(cornerRadius: 2)
                                .fill(healthColor)
                                .frame(width: geo.size.width * min(status.healthPercent, 100) / 100)
                        }
                    }
                    .frame(height: 4)

                    Spacer().frame(height: 6)

                    Text("\(status.maxCapacity) / \(status.designCapacity) mAh")
                        .font(.system(size: 10, design: .rounded))
                        .foregroundStyle(.tertiary)

                } else {
                    Text("--%")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.quaternary)
                }

                Spacer()

                // Delta badges
                HStack(spacing: 6) {
                    if let delta = entry.healthDelta30 {
                        deltaTag(
                            text: String(format: "%+.2f%%", delta),
                            color: delta < 0 ? .red : delta > 0 ? .green : .secondary
                        )
                    }
                    if let cycles = entry.cyclesDelta30 {
                        deltaTag(
                            text: String(format: "%+d cyc", cycles),
                            color: .blue
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Right: sparkline
            VStack(alignment: .trailing, spacing: 4) {
                Text("30 DAYS")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .tracking(0.5)

                healthSparkline
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity)
        }
        .containerBackground(for: .widget) {
            Color.clear
        }
    }

    private func deltaTag(text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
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
                .foregroundStyle(
                    .linearGradient(
                        colors: [healthColor.opacity(0.25), healthColor.opacity(0.02)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                LineMark(
                    x: .value("Date", sample.date),
                    y: .value("Health", sample.healthPercent)
                )
                .foregroundStyle(healthColor)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
        } else {
            RoundedRectangle(cornerRadius: 6)
                .fill(.quaternary.opacity(0.3))
                .overlay {
                    Text("Not enough data")
                        .font(.system(size: 9, design: .rounded))
                        .foregroundStyle(.tertiary)
                }
        }
    }

    private var healthColor: Color {
        guard let hp = entry.status?.healthPercent else { return .secondary }
        switch hp {
        case ..<70: return .red
        case ..<85: return .yellow
        default: return .green
        }
    }
}
