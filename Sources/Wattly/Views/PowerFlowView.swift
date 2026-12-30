import SwiftUI
import WattlyKit

// MARK: - PowerFlowView

/// Node diagram of where power is going: Adapter and Battery feed the Mac.
///
///   Adapter ───────────▶ Mac
///        ╲             ╱
///         ▶ Battery ──
///
/// Only edges that carry power are drawn, with small dots travelling along
/// them. Numbers are shown only when they are measured (see
/// `PowerFlowData.systemWattsKnown`); the adapter's rating is labelled as a
/// rating, never as a flow.
struct PowerFlowView: View {
    let data: PowerFlowData

    @State private var isVisible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.fontScale) private var fontScale

    private let nodeSize: CGFloat = 38

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            diagram
                .frame(height: diagramHeight)
            Text(localized: summary)
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Power flow")
        .accessibilityValue(summary)
    }

    // MARK: Diagram

    /// Room under each node for its two text lines, grown with the text-size setting.
    private var labelHeight: CGFloat { 34 * fontScale + 6 }

    /// Two node rows (top: adapter + Mac, bottom: battery), each node plus labels.
    private var diagramHeight: CGFloat { 2 * (nodeSize + labelHeight) + 8 }

    private var diagram: some View {
        GeometryReader { geo in
            let layout = Layout(size: geo.size, nodeSize: nodeSize, labelHeight: labelHeight)
            ZStack {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isVisible || reduceMotion)) { context in
                    Canvas { ctx, _ in
                        let phase = reduceMotion ? 0.5 : context.date.timeIntervalSinceReferenceDate
                        for edge in activeEdges {
                            draw(edge, layout: layout, phase: phase, in: &ctx)
                        }
                    }
                }

                node(.adapter, at: layout.adapter)
                node(.battery, at: layout.battery)
                node(.mac, at: layout.mac)
            }
        }
    }

    private enum NodeKind { case adapter, battery, mac }

    private struct Edge {
        let from: NodeKind
        let to: NodeKind
        let color: Color
        let watts: Double
    }

    private struct Layout {
        let adapter: CGPoint
        let battery: CGPoint
        let mac: CGPoint
        let radius: CGFloat

        init(size: CGSize, nodeSize: CGFloat, labelHeight: CGFloat) {
            let top = nodeSize / 2 + 2
            // Keep side nodes ~60pt in from the edges so their labels never clip.
            let inset = min(max(60, size.width * 0.12), size.width / 2 - 40)
            adapter = CGPoint(x: inset, y: top)
            mac = CGPoint(x: size.width - inset, y: top)
            battery = CGPoint(x: size.width / 2, y: size.height - labelHeight - nodeSize / 2)
            radius = nodeSize / 2 + 4
        }

        func point(_ kind: NodeKind) -> CGPoint {
            switch kind {
            case .adapter: return adapter
            case .battery: return battery
            case .mac: return mac
            }
        }
    }

    private var activeEdges: [Edge] {
        switch data.direction {
        case .idle:
            return data.adapterRatedWatts != nil
                ? [Edge(from: .adapter, to: .mac, color: Brand.accent, watts: data.adapterWatts)]
                : []
        case .discharging:
            return [Edge(from: .battery, to: .mac, color: Color.primary.opacity(0.6), watts: data.batteryWatts)]
        case .charging:
            return [
                Edge(from: .adapter, to: .mac, color: Brand.accent, watts: data.systemWatts),
                Edge(from: .adapter, to: .battery, color: Brand.accent, watts: data.batteryWatts),
            ]
        case .supplementing:
            return [
                Edge(from: .adapter, to: .mac, color: Brand.accent, watts: data.adapterWatts),
                Edge(from: .battery, to: .mac, color: Color.primary.opacity(0.6), watts: data.batteryWatts),
            ]
        }
    }

    private func curve(_ edge: Edge, layout: Layout) -> (CGPoint, CGPoint, CGPoint) {
        let a = layout.point(edge.from)
        let b = layout.point(edge.to)
        // Straight across the top; gentle bends into / out of the battery.
        let control: CGPoint
        if edge.to == .battery {
            control = CGPoint(x: a.x, y: b.y)
        } else if edge.from == .battery {
            control = CGPoint(x: b.x, y: a.y)
        } else {
            control = CGPoint(x: (a.x + b.x) / 2, y: a.y)
        }
        // Start/end on the node rims, not their centres.
        let start = a.moved(toward: control, by: layout.radius)
        let end = b.moved(toward: control, by: layout.radius)
        return (start, control, end)
    }

    private func draw(_ edge: Edge, layout: Layout, phase: TimeInterval, in ctx: inout GraphicsContext) {
        let (p0, c, p1) = curve(edge, layout: layout)
        var path = Path()
        path.move(to: p0)
        path.addQuadCurve(to: p1, control: c)
        ctx.stroke(path, with: .color(edge.color.opacity(0.35)),
                   style: StrokeStyle(lineWidth: 2, lineCap: .round))

        // Travelling dots: more power → a little faster.
        let speed = 0.35 + min(edge.watts, 100) / 250
        let count = 3
        for i in 0..<count {
            let t = (phase * speed + Double(i) / Double(count)).truncatingRemainder(dividingBy: 1)
            let p = quadPoint(p0, c, p1, t: t)
            let fade = min(t / 0.15, (1 - t) / 0.15, 1)
            let dot = Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6))
            ctx.fill(dot, with: .color(edge.color.opacity(0.9 * fade)))
        }
    }

    private func quadPoint(_ p0: CGPoint, _ c: CGPoint, _ p1: CGPoint, t: Double) -> CGPoint {
        let u = 1 - t
        return CGPoint(
            x: u * u * p0.x + 2 * u * t * c.x + t * t * p1.x,
            y: u * u * p0.y + 2 * u * t * c.y + t * t * p1.y
        )
    }

    // MARK: Nodes

    private func node(_ kind: NodeKind, at point: CGPoint) -> some View {
        let info = nodeInfo(kind)
        return VStack(spacing: 4) {
            Image(systemName: info.icon)
                .scaledFont(.callout, weight: .semibold)
                .foregroundStyle(info.active ? info.color : Color.secondary)
                .frame(width: nodeSize, height: nodeSize)
                .background(
                    Circle().fill((info.active ? info.color : Color.secondary).opacity(info.active ? 0.15 : 0.08))
                )
                .overlay(
                    Circle().strokeBorder((info.active ? info.color : Color.secondary).opacity(0.3), lineWidth: 1)
                )
            VStack(spacing: 1) {
                Text(localized: info.title)
                    .scaledFont(.caption2, weight: .medium)
                    .foregroundStyle(.secondary)
                Text(localized: info.value)
                    .scaledFont(.caption, weight: .semibold, monospacedDigit: true)
                    .foregroundStyle(info.active ? .primary : .secondary)
            }
            .fixedSize()
            // Exact label slot so the circle lands on the node's point.
            .frame(height: labelHeight - 4, alignment: .top)
        }
        // Center the node+labels stack so the circle sits on `point`.
        .position(x: point.x, y: point.y + labelHeight / 2)
    }

    private struct NodeInfo {
        let icon: String
        let title: String
        let value: String
        let color: Color
        let active: Bool
    }

    private func nodeInfo(_ kind: NodeKind) -> NodeInfo {
        let connected = data.adapterRatedWatts != nil || data.adapterWatts > 0
        switch kind {
        case .adapter:
            let value: String
            if data.adapterWatts > 0.05 {
                value = watts(data.adapterWatts)
            } else if data.direction == .discharging, data.adapterRatedWatts != nil {
                value = "Paused"
            } else if let rated = data.adapterRatedWatts {
                value = String(localized: "\(Int(rated.rounded())) W max")
            } else {
                value = "Unplugged"
            }
            return NodeInfo(icon: "powerplug.fill", title: "Adapter", value: value, color: Brand.accent, active: connected)
        case .battery:
            let value: String
            let color: Color
            switch data.direction {
            case .charging:
                value = "+" + watts(data.batteryWatts)
                color = Brand.accent
            case .discharging, .supplementing:
                value = "−" + watts(data.batteryWatts)
                color = .primary
            case .idle:
                value = "Resting"
                color = .secondary
            }
            return NodeInfo(icon: "battery.75percent", title: "Battery", value: value, color: color,
                            active: data.direction != .idle)
        case .mac:
            return NodeInfo(icon: "laptopcomputer", title: "Mac",
                            value: data.systemWattsKnown ? watts(data.systemWatts)
                                : (data.direction == .discharging || !connected ? "On battery" : "On adapter"),
                            color: .primary, active: true)
        }
    }

    private func watts(_ value: Double) -> String {
        value >= 10 ? String(format: "%.0f W", value) : String(format: "%.1f W", value)
    }

    // MARK: Summary

    private var summary: String {
        switch data.direction {
        case .idle:
            if data.adapterRatedWatts == nil { return "Nothing is drawing power right now." }
            return "The adapter is powering your Mac. The battery is resting — not charging or draining."
        case .discharging:
            if data.adapterRatedWatts != nil {
                return "Plugged in, but running on battery: Wattly is draining it to your charge limit."
            }
            return String(localized: "Running on battery, using \(watts(data.batteryWatts)).")
        case .charging:
            return String(localized: "The adapter is powering your Mac and charging the battery at \(watts(data.batteryWatts)).")
        case .supplementing:
            return String(localized: "The adapter can't keep up, so the battery is adding \(watts(data.batteryWatts)).")
        }
    }
}

private extension CGPoint {
    /// Move `distance` points from self toward `target`.
    func moved(toward target: CGPoint, by distance: CGFloat) -> CGPoint {
        let dx = target.x - x, dy = target.y - y
        let len = max(sqrt(dx * dx + dy * dy), 0.001)
        return CGPoint(x: x + dx / len * distance, y: y + dy / len * distance)
    }
}
