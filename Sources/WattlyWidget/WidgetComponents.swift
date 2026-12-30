import SwiftUI
import Charts
import WidgetKit
import BatteryKit
import WattlyKit

// MARK: - Entry data helpers

extension BatteryEntry {
    /// Daily history plus today's live reading, so a trend ends at the
    /// value the widget's headline shows.
    var trend: [BatterySample] {
        guard let status = liveSample else { return samples }
        var out = samples
        if let last = out.last, Calendar.current.isDate(last.date, inSameDayAs: status.date) {
            out.removeLast()
        }
        out.append(status)
        return out
    }

    private var liveSample: BatterySample? {
        guard let s = status, s.designCapacity > 0 else { return nil }
        return BatterySample(date: date, maxCapacity: s.maxCapacity, designCapacity: s.designCapacity,
                             cycleCount: s.cycleCount, healthPercent: s.healthPercent)
    }
}

// MARK: - Value column

/// The left side of every metric widget: a header, one large value, and up
/// to two short lines under it.
struct WidgetValueColumn: View {
    let icon: String
    let title: String
    var tint: Color = .secondary
    let value: String
    var unit: String? = nil
    var valueColor: Color = .primary
    var caption: String? = nil
    var captionColor: Color = .secondary
    var detail: String? = nil
    var large = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WidgetSectionHeader(icon: icon, title: title, iconColor: tint)
            Spacer(minLength: 6)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: large ? 30 : 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(valueColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                if let unit {
                    Text(unit)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            if let caption {
                Text(caption)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(captionColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.top, 2)
            }
            if let detail {
                Text(detail)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.top, 3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Right-hand panel

/// A quiet rounded panel for the right half of a medium widget, with a small
/// label in its corner ("24 小時", "趨勢").
struct WidgetPanel<Content: View>: View {
    let label: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(widgetL(label))
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .trailing)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(8)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: - Line chart

/// A line (with soft fill) whose vertical range fits the data, so a small
/// change still reads as a shape and a flat series sits in the middle.
struct WidgetLineChart: View {
    struct Point: Identifiable {
        let date: Date
        let value: Double
        var id: Date { date }
    }

    let points: [Point]
    let color: Color
    var minSpan: Double = 1
    /// Space points evenly instead of by time: daily history has long gaps,
    /// and a reading from minutes ago would otherwise draw as a cliff.
    var evenlySpaced = false

    var body: some View {
        if points.count >= 2 {
            let values = points.map(\.value)
            let lo = values.min()!, hi = values.max()!
            let pad = max((hi - lo) * 0.15, minSpan / 2)
            let domain = (lo - pad)...(hi + pad)
            let xs: [Double] = evenlySpaced
                ? points.indices.map(Double.init)
                : points.map { $0.date.timeIntervalSince1970 }
            Chart(Array(zip(xs, points)), id: \.0) { x, p in
                AreaMark(x: .value("X", x),
                         yStart: .value("Base", domain.lowerBound),
                         yEnd: .value("Value", p.value))
                    .foregroundStyle(.linearGradient(colors: [color.opacity(0.28), color.opacity(0.02)],
                                                     startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.catmullRom)
                LineMark(x: .value("X", x), y: .value("Value", p.value))
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.catmullRom)
            }
            .chartYScale(domain: domain)
            .chartXScale(domain: xs.first!...xs.last!)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartPlotStyle { $0.clipped() }
        } else {
            Text("Not enough data yet")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

extension WidgetLineChart {
    init(samples: [BatterySample], color: Color, minSpan: Double = 1, value: (BatterySample) -> Double) {
        self.init(points: samples.map { Point(date: $0.date, value: value($0)) }, color: color,
                  minSpan: minSpan, evenlySpaced: true)
    }

    init(live: [LiveSample], color: Color, minSpan: Double = 1, value: (LiveSample) -> Double?) {
        self.init(points: live.compactMap { s in value(s).map { Point(date: s.date, value: $0) } },
                  color: color, minSpan: minSpan)
    }
}

// MARK: - Limit bar

/// Charge bar with the limit marked, shared by the charge widgets.
struct WidgetLimitBar: View {
    let percent: Int
    let limit: Int?
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule().fill(WidgetColors.batteryLevel(percent))
                    .frame(width: max(height, w * CGFloat(min(percent, 100)) / 100))
                if let limit {
                    Capsule().fill(.white)
                        .frame(width: 2.5, height: height + 4)
                        .shadow(color: .black.opacity(0.3), radius: 1)
                        .offset(x: w * CGFloat(limit) / 100 - 1.25)
                }
            }
        }
        .frame(height: height + 4)
    }
}
