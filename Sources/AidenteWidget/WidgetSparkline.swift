import SwiftUI
import Charts
import AidenteKit

/// Reusable sparkline chart for widget metric views.
struct WidgetSparkline: View {
    let samples: [BatterySample]
    let color: Color
    let value: (BatterySample) -> Double
    var showArea: Bool = false

    var body: some View {
        if samples.count >= 2 {
            Chart(samples, id: \.date) { sample in
                if showArea {
                    AreaMark(
                        x: .value("Date", sample.date),
                        y: .value("Value", value(sample))
                    )
                    .foregroundStyle(color.opacity(0.2))
                }
                LineMark(
                    x: .value("Date", sample.date),
                    y: .value("Value", value(sample))
                )
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
        } else {
            RoundedRectangle(cornerRadius: 4)
                .fill(color.opacity(0.1))
                .overlay {
                    Text("--")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
        }
    }
}
