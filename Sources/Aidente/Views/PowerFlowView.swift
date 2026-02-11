import SwiftUI
import AidenteKit

// MARK: - SankeyBand Shape

/// Filled bezier band connecting two vertical port ranges.
private struct SankeyBand: Shape {
    let xStart: CGFloat
    let xEnd: CGFloat
    let yStartTop: CGFloat
    let yStartBottom: CGFloat
    let yEndTop: CGFloat
    let yEndBottom: CGFloat

    func path(in rect: CGRect) -> Path {
        let cpOffset = 0.45 * (xEnd - xStart)
        var p = Path()
        // Top edge: left → right
        p.move(to: CGPoint(x: xStart, y: yStartTop))
        p.addCurve(
            to: CGPoint(x: xEnd, y: yEndTop),
            control1: CGPoint(x: xStart + cpOffset, y: yStartTop),
            control2: CGPoint(x: xEnd - cpOffset, y: yEndTop)
        )
        // Right edge: top → bottom
        p.addLine(to: CGPoint(x: xEnd, y: yEndBottom))
        // Bottom edge: right → left
        p.addCurve(
            to: CGPoint(x: xStart, y: yStartBottom),
            control1: CGPoint(x: xEnd - cpOffset, y: yEndBottom),
            control2: CGPoint(x: xStart + cpOffset, y: yStartBottom)
        )
        p.closeSubpath()
        return p
    }
}

// MARK: - SankeyCenterLine Shape

/// Center-line path for animated flow dashes along a band.
private struct SankeyCenterLine: Shape {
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

// MARK: - PowerFlowView

/// Sankey-style power flow diagram showing energy paths between
/// adapter, battery, and system. Four layouts handle every scenario:
///   1. Idle / Charge-limit — adapter → system
///   2. Discharge — battery → system
///   3. Charging — adapter → battery + system (split)
///   4. Underpowered charger — adapter + battery → system (merge)
struct PowerFlowView: View {
    let data: PowerFlowData

    @State private var dashPhase: CGFloat = 0

    private let minBandHeight: CGFloat = 16
    private let bandGap: CGFloat = 6
    private let nodeSize: CGFloat = 28
    private let smallNodeSize: CGFloat = 22
    private let iconInset: CGFloat = 36

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            canvas(width: w, height: h)
        }
        .frame(minHeight: 60, idealHeight: 100, maxHeight: 140)
        .id(data.direction)
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.35), value: data.direction)
        .onAppear { startAnimation() }
    }

    // MARK: - Layout Router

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

    // MARK: - Case 1 & 2: Single Band

    private func singleBandLayout(
        width w: CGFloat, height h: CGFloat,
        sourceIcon: String, sourceColor: Color,
        watts: Double,
        destIcon: String, destColor: Color
    ) -> some View {
        let bandH = max(minBandHeight, h * 0.4)
        let midY = h / 2
        let xL = iconInset
        let xR = w - iconInset

        return ZStack {
            // Band fill
            SankeyBand(
                xStart: xL, xEnd: xR,
                yStartTop: midY - bandH / 2, yStartBottom: midY + bandH / 2,
                yEndTop: midY - bandH / 2, yEndBottom: midY + bandH / 2
            )
            .fill(bandGradient(sourceColor, from: xL, to: xR, in: w))

            // Animated dashes
            if watts > 0.5 {
                SankeyCenterLine(xStart: xL, xEnd: xR, yStart: midY, yEnd: midY)
                    .stroke(
                        sourceColor.opacity(0.5),
                        style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [8, 6], dashPhase: dashPhase)
                    )
            }

            // Watt label
            wattLabel(watts, at: CGPoint(x: (xL + xR) / 2, y: midY))

            // Source node
            nodeIcon(sourceIcon, color: sourceColor, size: nodeSize)
                .position(x: iconInset / 2, y: midY)

            // Dest node
            nodeIcon(destIcon, color: destColor, size: nodeSize)
                .position(x: w - iconInset / 2, y: midY)
        }
    }

    // MARK: - Case 3: Charging Split (adapter → battery + system)

    private func chargingSplitLayout(width w: CGFloat, height h: CGFloat) -> some View {
        let color: Color = .green
        let (h1, h2) = bandHeights(watts1: data.batteryWatts, watts2: data.systemWatts, totalHeight: h)
        let mergedH = h1 + h2
        let midY = h / 2

        // Left (merged) side: single port spanning both bands
        let xL = iconInset
        let xR = w - iconInset
        let mergedTop = midY - mergedH / 2
        let mergedBottom = midY + mergedH / 2

        // Right (split) side: two ports with gap
        let splitTop1 = midY - (h1 + bandGap / 2 + h2) / 2
        let splitBot1 = splitTop1 + h1
        let splitTop2 = splitBot1 + bandGap
        let splitBot2 = splitTop2 + h2

        let midY1 = (splitTop1 + splitBot1) / 2
        let midY2 = (splitTop2 + splitBot2) / 2

        return ZStack {
            // Top band (battery)
            SankeyBand(
                xStart: xL, xEnd: xR,
                yStartTop: mergedTop, yStartBottom: mergedTop + h1,
                yEndTop: splitTop1, yEndBottom: splitBot1
            )
            .fill(bandGradient(color, from: xL, to: xR, in: w))

            // Bottom band (system)
            SankeyBand(
                xStart: xL, xEnd: xR,
                yStartTop: mergedTop + h1, yStartBottom: mergedBottom,
                yEndTop: splitTop2, yEndBottom: splitBot2
            )
            .fill(bandGradient(color.opacity(0.7), from: xL, to: xR, in: w))

            // Animated dashes
            if data.batteryWatts > 0.5 {
                SankeyCenterLine(
                    xStart: xL, xEnd: xR,
                    yStart: mergedTop + h1 / 2,
                    yEnd: midY1
                )
                .stroke(
                    color.opacity(0.5),
                    style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [8, 6], dashPhase: dashPhase)
                )
            }
            if data.systemWatts > 0.5 {
                SankeyCenterLine(
                    xStart: xL, xEnd: xR,
                    yStart: mergedTop + h1 + h2 / 2,
                    yEnd: midY2
                )
                .stroke(
                    color.opacity(0.5),
                    style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [8, 6], dashPhase: dashPhase)
                )
            }

            // Watt labels
            wattLabel(data.batteryWatts, at: CGPoint(x: (xL + xR) / 2, y: (mergedTop + h1 / 2 + midY1) / 2))
            wattLabel(data.systemWatts, at: CGPoint(x: (xL + xR) / 2, y: (mergedTop + h1 + h2 / 2 + midY2) / 2))

            // Source: adapter
            nodeIcon("bolt.fill", color: color, size: nodeSize)
                .position(x: iconInset / 2, y: midY)
            // Total watt label under source
            Text(String(format: "%.0fW", data.adapterWatts))
                .scaledFont(size: 9, weight: .medium, design: .monospaced)
                .foregroundStyle(color)
                .position(x: iconInset / 2, y: midY + nodeSize / 2 + 8)

            // Dest: battery
            nodeIcon("battery.100percent.bolt", color: color, size: smallNodeSize)
                .position(x: w - iconInset / 2, y: midY1)

            // Dest: system
            nodeIcon("laptopcomputer", color: .secondary, size: smallNodeSize)
                .position(x: w - iconInset / 2, y: midY2)
        }
    }

    // MARK: - Case 4: Supplementing Merge (adapter + battery → system)

    private func supplementingMergeLayout(width w: CGFloat, height h: CGFloat) -> some View {
        let (h1, h2) = bandHeights(watts1: data.adapterWatts, watts2: data.batteryWatts, totalHeight: h)
        let mergedH = h1 + h2
        let midY = h / 2

        let xL = iconInset
        let xR = w - iconInset

        // Left (split) side
        let splitTop1 = midY - (h1 + bandGap / 2 + h2) / 2
        let splitBot1 = splitTop1 + h1
        let splitTop2 = splitBot1 + bandGap
        let splitBot2 = splitTop2 + h2

        // Right (merged) side
        let mergedTop = midY - mergedH / 2
        let mergedBottom = midY + mergedH / 2

        let midY1 = (splitTop1 + splitBot1) / 2
        let midY2 = (splitTop2 + splitBot2) / 2

        return ZStack {
            // Top band (adapter)
            SankeyBand(
                xStart: xL, xEnd: xR,
                yStartTop: splitTop1, yStartBottom: splitBot1,
                yEndTop: mergedTop, yEndBottom: mergedTop + h1
            )
            .fill(bandGradient(.blue, from: xL, to: xR, in: w))

            // Bottom band (battery)
            SankeyBand(
                xStart: xL, xEnd: xR,
                yStartTop: splitTop2, yStartBottom: splitBot2,
                yEndTop: mergedTop + h1, yEndBottom: mergedBottom
            )
            .fill(bandGradient(.orange, from: xL, to: xR, in: w))

            // Animated dashes
            if data.adapterWatts > 0.5 {
                SankeyCenterLine(
                    xStart: xL, xEnd: xR,
                    yStart: midY1,
                    yEnd: mergedTop + h1 / 2
                )
                .stroke(
                    Color.blue.opacity(0.5),
                    style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [8, 6], dashPhase: dashPhase)
                )
            }
            if data.batteryWatts > 0.5 {
                SankeyCenterLine(
                    xStart: xL, xEnd: xR,
                    yStart: midY2,
                    yEnd: mergedTop + h1 + h2 / 2
                )
                .stroke(
                    Color.orange.opacity(0.5),
                    style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [8, 6], dashPhase: dashPhase)
                )
            }

            // Watt labels
            wattLabel(data.adapterWatts, at: CGPoint(x: (xL + xR) / 2, y: (midY1 + mergedTop + h1 / 2) / 2))
            wattLabel(data.batteryWatts, at: CGPoint(x: (xL + xR) / 2, y: (midY2 + mergedTop + h1 + h2 / 2) / 2))

            // Source: adapter
            nodeIcon("bolt.fill", color: .blue, size: smallNodeSize)
                .position(x: iconInset / 2, y: midY1)

            // Source: battery
            nodeIcon("minus.plus.batteryblock.fill", color: .orange, size: smallNodeSize)
                .position(x: iconInset / 2, y: midY2)

            // Dest: system
            nodeIcon("laptopcomputer", color: .secondary, size: nodeSize)
                .position(x: w - iconInset / 2, y: midY)
            // Total watt label under dest
            Text(String(format: "%.0fW", data.systemWatts))
                .scaledFont(size: 9, weight: .medium, design: .monospaced)
                .foregroundStyle(.secondary)
                .position(x: w - iconInset / 2, y: midY + nodeSize / 2 + 8)
        }
    }

    // MARK: - Components

    private func nodeIcon(_ name: String, color: Color, size: CGFloat) -> some View {
        let iconSize = size * 0.55
        let radius = size * 0.28
        return Image(systemName: name)
            .scaledFont(size: iconSize, weight: .semibold)
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: radius)
                    .fill(color.opacity(0.12))
            )
    }

    private func wattLabel(_ watts: Double, at point: CGPoint) -> some View {
        Text(String(format: "%.1fW", watts))
            .scaledFont(size: 10, weight: .semibold, design: .monospaced)
            .lineLimit(1)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(.background.opacity(0.85))
            )
            .position(point)
    }

    private func bandGradient(_ color: Color, from xL: CGFloat, to xR: CGFloat, in totalWidth: CGFloat) -> LinearGradient {
        LinearGradient(
            colors: [color.opacity(0.25), color.opacity(0.12)],
            startPoint: UnitPoint(x: xL / totalWidth, y: 0.5),
            endPoint: UnitPoint(x: xR / totalWidth, y: 0.5)
        )
    }

    /// Compute proportional band heights with a minimum floor.
    private func bandHeights(watts1: Double, watts2: Double, totalHeight: CGFloat) -> (CGFloat, CGFloat) {
        let total = max(watts1 + watts2, 0.01)
        let available = totalHeight * 0.7 // Use 70% of height for bands
        var h1 = CGFloat(watts1 / total) * available
        var h2 = CGFloat(watts2 / total) * available

        // Enforce minimum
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

    private func startAnimation() {
        withAnimation(.linear(duration: 0.8).repeatForever(autoreverses: false)) {
            dashPhase = -14
        }
    }
}
