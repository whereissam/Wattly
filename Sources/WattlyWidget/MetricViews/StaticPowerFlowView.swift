import SwiftUI
import WattlyKit

// MARK: - Shapes (duplicated from PowerFlowView since originals are file-private)

/// Filled bezier band connecting two vertical port ranges.
struct WidgetSankeyBand: Shape {
    let xStart: CGFloat
    let xEnd: CGFloat
    let yStartTop: CGFloat
    let yStartBottom: CGFloat
    let yEndTop: CGFloat
    let yEndBottom: CGFloat

    func path(in rect: CGRect) -> Path {
        let cpOffset = 0.45 * (xEnd - xStart)
        var p = Path()
        p.move(to: CGPoint(x: xStart, y: yStartTop))
        p.addCurve(
            to: CGPoint(x: xEnd, y: yEndTop),
            control1: CGPoint(x: xStart + cpOffset, y: yStartTop),
            control2: CGPoint(x: xEnd - cpOffset, y: yEndTop)
        )
        p.addLine(to: CGPoint(x: xEnd, y: yEndBottom))
        p.addCurve(
            to: CGPoint(x: xStart, y: yStartBottom),
            control1: CGPoint(x: xEnd - cpOffset, y: yEndBottom),
            control2: CGPoint(x: xStart + cpOffset, y: yStartBottom)
        )
        p.closeSubpath()
        return p
    }
}

/// Center-line path for dashed flow indicator along a band.
struct WidgetSankeyCenterLine: Shape {
    let xStart: CGFloat
    let xEnd: CGFloat
    let yStart: CGFloat
    let yEnd: CGFloat

    func path(in rect: CGRect) -> Path {
        let cpOffset = 0.45 * (xEnd - xStart)
        var p = Path()
        p.move(to: CGPoint(x: xStart, y: yStart))
        p.addCurve(
            to: CGPoint(x: xEnd, y: yEnd),
            control1: CGPoint(x: xStart + cpOffset, y: yStart),
            control2: CGPoint(x: xEnd - cpOffset, y: yEnd)
        )
        return p
    }
}

// MARK: - StaticPowerFlowView (medium widget)

/// Static Sankey-style power flow diagram for the widget (no animation).
struct StaticPowerFlowView: View {
    let data: PowerFlowData

    private let minBandHeight: CGFloat = 18
    private let bandGap: CGFloat = 6
    private let nodeSize: CGFloat = 26
    private let smallNodeSize: CGFloat = 22
    private let panelWidth: CGFloat = 38

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(.quaternary)

                canvas(width: w, height: h)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private func canvas(width w: CGFloat, height h: CGFloat) -> some View {
        switch data.direction {
        case .idle:
            singleBandLayout(
                width: w, height: h,
                sourceIcon: "bolt.fill", sourceColor: .blue,
                watts: data.systemWatts,
                destIcon: "laptopcomputer", destColor: .secondary
            )
        case .discharging:
            singleBandLayout(
                width: w, height: h,
                sourceIcon: "minus.plus.batteryblock.fill", sourceColor: .orange,
                watts: data.batteryWatts,
                destIcon: "laptopcomputer", destColor: .secondary
            )
        case .charging:
            chargingSplitLayout(width: w, height: h)
        case .supplementing:
            supplementingMergeLayout(width: w, height: h)
        }
    }

    // MARK: - Single Band

    private func singleBandLayout(
        width w: CGFloat, height h: CGFloat,
        sourceIcon: String, sourceColor: Color,
        watts: Double,
        destIcon: String, destColor: Color
    ) -> some View {
        let bandH = max(minBandHeight, h * 0.5)
        let midY = h / 2
        let xL = panelWidth
        let xR = w - panelWidth

        return ZStack {
            WidgetSankeyBand(
                xStart: xL, xEnd: xR,
                yStartTop: midY - bandH / 2, yStartBottom: midY + bandH / 2,
                yEndTop: midY - bandH / 2, yEndBottom: midY + bandH / 2
            )
            .fill(bandGradient(sourceColor, from: xL, to: xR, in: w))

            if watts > 0.5 {
                WidgetSankeyCenterLine(xStart: xL, xEnd: xR, yStart: midY, yEnd: midY)
                    .stroke(
                        sourceColor.opacity(0.5),
                        style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [8, 6], dashPhase: 0)
                    )
            }

            wattLabel(watts, at: CGPoint(x: (xL + xR) / 2, y: midY), fontSize: 12)
            nodeIcon(sourceIcon, color: sourceColor, size: nodeSize)
                .position(x: panelWidth / 2, y: midY)
            nodeIcon(destIcon, color: destColor, size: nodeSize)
                .position(x: w - panelWidth / 2, y: midY)
        }
    }

    // MARK: - Charging Split

    private func chargingSplitLayout(width w: CGFloat, height h: CGFloat) -> some View {
        let color: Color = .green
        let (h1, h2) = bandHeights(watts1: data.batteryWatts, watts2: data.systemWatts, totalHeight: h)
        let mergedH = h1 + h2
        let midY = h / 2
        let xL = panelWidth
        let xR = w - panelWidth
        let mergedTop = midY - mergedH / 2

        let splitTop1 = midY - (h1 + bandGap / 2 + h2) / 2
        let splitBot1 = splitTop1 + h1
        let splitTop2 = splitBot1 + bandGap
        let splitBot2 = splitTop2 + h2

        let midY1 = (splitTop1 + splitBot1) / 2
        let midY2 = (splitTop2 + splitBot2) / 2

        return ZStack {
            WidgetSankeyBand(
                xStart: xL, xEnd: xR,
                yStartTop: mergedTop, yStartBottom: mergedTop + h1,
                yEndTop: splitTop1, yEndBottom: splitBot1
            )
            .fill(bandGradient(color, from: xL, to: xR, in: w))

            WidgetSankeyBand(
                xStart: xL, xEnd: xR,
                yStartTop: mergedTop + h1, yStartBottom: mergedTop + mergedH,
                yEndTop: splitTop2, yEndBottom: splitBot2
            )
            .fill(bandGradient(color.opacity(0.7), from: xL, to: xR, in: w))

            wattLabel(data.batteryWatts, at: CGPoint(x: (xL + xR) / 2, y: (mergedTop + h1 / 2 + midY1) / 2), fontSize: 10)
            wattLabel(data.systemWatts, at: CGPoint(x: (xL + xR) / 2, y: (mergedTop + h1 + h2 / 2 + midY2) / 2), fontSize: 10)

            nodeIcon("bolt.fill", color: color, size: nodeSize)
                .position(x: panelWidth / 2, y: midY)
            nodeIcon("battery.100percent.bolt", color: color, size: smallNodeSize)
                .position(x: w - panelWidth / 2, y: midY1)
            nodeIcon("laptopcomputer", color: .secondary, size: smallNodeSize)
                .position(x: w - panelWidth / 2, y: midY2)
        }
    }

    // MARK: - Supplementing Merge

    private func supplementingMergeLayout(width w: CGFloat, height h: CGFloat) -> some View {
        let (h1, h2) = bandHeights(watts1: data.adapterWatts, watts2: data.batteryWatts, totalHeight: h)
        let mergedH = h1 + h2
        let midY = h / 2
        let xL = panelWidth
        let xR = w - panelWidth

        let splitTop1 = midY - (h1 + bandGap / 2 + h2) / 2
        let splitBot1 = splitTop1 + h1
        let splitTop2 = splitBot1 + bandGap
        let splitBot2 = splitTop2 + h2

        let mergedTop = midY - mergedH / 2

        let midY1 = (splitTop1 + splitBot1) / 2
        let midY2 = (splitTop2 + splitBot2) / 2

        return ZStack {
            WidgetSankeyBand(
                xStart: xL, xEnd: xR,
                yStartTop: splitTop1, yStartBottom: splitBot1,
                yEndTop: mergedTop, yEndBottom: mergedTop + h1
            )
            .fill(bandGradient(.blue, from: xL, to: xR, in: w))

            WidgetSankeyBand(
                xStart: xL, xEnd: xR,
                yStartTop: splitTop2, yStartBottom: splitBot2,
                yEndTop: mergedTop + h1, yEndBottom: mergedTop + mergedH
            )
            .fill(bandGradient(.orange, from: xL, to: xR, in: w))

            wattLabel(data.adapterWatts, at: CGPoint(x: (xL + xR) / 2, y: (midY1 + mergedTop + h1 / 2) / 2), fontSize: 10)
            wattLabel(data.batteryWatts, at: CGPoint(x: (xL + xR) / 2, y: (midY2 + mergedTop + h1 + h2 / 2) / 2), fontSize: 10)

            nodeIcon("bolt.fill", color: .blue, size: smallNodeSize)
                .position(x: panelWidth / 2, y: midY1)
            nodeIcon("minus.plus.batteryblock.fill", color: .orange, size: smallNodeSize)
                .position(x: panelWidth / 2, y: midY2)
            nodeIcon("laptopcomputer", color: .secondary, size: nodeSize)
                .position(x: w - panelWidth / 2, y: midY)
        }
    }

    // MARK: - Components

    private func nodeIcon(_ name: String, color: Color, size: CGFloat) -> some View {
        let iconSize = size * 0.55
        let radius = size * 0.25
        return Image(systemName: name)
            .font(.system(size: iconSize, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: radius)
                    .fill(color.opacity(0.12))
            )
    }

    private func wattLabel(_ watts: Double, at point: CGPoint, fontSize: CGFloat) -> some View {
        // 0 here means "not measured" (see PowerFlowData.systemWattsKnown).
        Text(watts > 0.05 ? String(format: "%.1fW", watts) : "—")
            .font(.system(size: fontSize, weight: .bold, design: .rounded))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.black.opacity(0.55), in: Capsule())
            .foregroundStyle(.white)
            .position(point)
    }

    private func bandGradient(_ color: Color, from xL: CGFloat, to xR: CGFloat, in totalWidth: CGFloat) -> LinearGradient {
        LinearGradient(
            colors: [color.opacity(0.30), color.opacity(0.15)],
            startPoint: UnitPoint(x: xL / totalWidth, y: 0.5),
            endPoint: UnitPoint(x: xR / totalWidth, y: 0.5)
        )
    }

    private func bandHeights(watts1: Double, watts2: Double, totalHeight: CGFloat) -> (CGFloat, CGFloat) {
        let total = max(watts1 + watts2, 0.01)
        let available = totalHeight * 0.7
        var h1 = CGFloat(watts1 / total) * available
        var h2 = CGFloat(watts2 / total) * available
        if h1 < minBandHeight {
            h1 = minBandHeight
            h2 = max(minBandHeight, available - h1)
        }
        if h2 < minBandHeight {
            h2 = minBandHeight
            h1 = max(minBandHeight, available - h2)
        }
        return (h1, h2)
    }
}
