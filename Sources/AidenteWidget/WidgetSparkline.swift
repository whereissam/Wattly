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
                    .foregroundStyle(
                        .linearGradient(
                            colors: [color.opacity(0.2), color.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
                LineMark(
                    x: .value("Date", sample.date),
                    y: .value("Value", value(sample))
                )
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
        } else {
            RoundedRectangle(cornerRadius: 6)
                .fill(color.opacity(0.06))
                .overlay {
                    Text("--")
                        .font(.system(size: 10))
                        .foregroundStyle(.quaternary)
                }
        }
    }
}
