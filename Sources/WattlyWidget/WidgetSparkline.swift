import SwiftUI
import WattlyKit

/// History sparkline; draws with `WidgetLineChart` so the range fits the data.
struct WidgetSparkline: View {
    let samples: [BatterySample]
    let color: Color
    let value: (BatterySample) -> Double
    var showArea: Bool = false
    var minSpan: Double = 8

    var body: some View {
        WidgetLineChart(samples: samples, color: color, minSpan: minSpan, value: value)
    }
}
