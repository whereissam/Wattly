import SwiftUI
import WattlyKit

/// Where the watts go, drawn as bands: sources on the left (adapter,
/// battery), destinations on the right (battery, Mac). Each band is as wide
/// as its share and carries its own number, so the split reads at a glance.
struct PowerSankeyView: View {
    let data: PowerFlowData

    struct Link: Identifiable {
        enum Node: String { case adapter, battery, mac }
        let from: Node
        let to: Node
        let watts: Double
        var id: String { from.rawValue + to.rawValue }
    }

    /// Links that carry power right now. Empty when nothing is measured.
    static func links(for data: PowerFlowData) -> [Link] {
        var links: [Link] = []
        switch data.direction {
        case .charging:
            if data.systemWattsKnown, data.systemWatts > 0.05 {
                links.append(Link(from: .adapter, to: .mac, watts: data.systemWatts))
            }
            links.append(Link(from: .adapter, to: .battery, watts: data.batteryWatts))
        case .discharging:
            let w = data.systemWattsKnown ? data.systemWatts : data.batteryWatts
            if w > 0.05 { links.append(Link(from: .battery, to: .mac, watts: w)) }
        case .supplementing:
            if data.adapterWatts > 0.05 {
                links.append(Link(from: .adapter, to: .mac, watts: data.adapterWatts))
            }
            links.append(Link(from: .battery, to: .mac, watts: data.batteryWatts))
        case .idle:
            if data.systemWattsKnown, data.systemWatts > 0.05 {
                links.append(Link(from: .adapter, to: .mac, watts: data.systemWatts))
            }
        }
        // A trickle (e.g. 0.2 W from the adapter while draining) is noise
        // next to the real flow and only squeezes the tiles.
        let total = links.reduce(0) { $0 + $1.watts }
        return links.filter { $0.watts >= 0.5 || $0.watts >= total * 0.2 }
    }

    /// Fill the space the parent gives (a dashboard chart box) and leave the
    /// explanation to the parent, so the box lines up with its neighbours.
    var compact = false

    private let tileWidth: CGFloat = 52
    private let gap: CGFloat = 8

    var body: some View {
        let links = Self.links(for: data)
        VStack(alignment: .leading, spacing: 8) {
            if links.isEmpty {
                Text(emptyText)
                    .scaledFont(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 90, maxHeight: compact ? .infinity : nil)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                diagram(links)
                    .frame(height: compact ? nil : 200)
                    .frame(maxHeight: compact ? .infinity : nil)
            }
            if !compact, let note {
                Text(note)
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Power flow")
        .accessibilityValue(links.map { "\(label($0.from)) → \(label($0.to)) \(watts($0.watts))" }.joined(separator: ", "))
    }

    // MARK: - Diagram

    /// Tiles on both sides; each band runs between its slice of the source
    /// tile and the whole destination tile, so ends line up (AlDente-style).
    private func diagram(_ links: [Link]) -> some View {
        GeometryReader { geo in
            let height = geo.size.height
            let leftNodes = distinct(links.map(\.from))
            let rightNodes = distinct(links.map(\.to))
            let leftFrames = stack(leftNodes, links: links, side: \.from, height: height, x: 0)
            let rightFrames = stack(rightNodes, links: links, side: \.to, height: height,
                                    x: geo.size.width - tileWidth)
            let x0 = tileWidth + bandGap
            let x1 = geo.size.width - tileWidth - bandGap
            let ends = bandEnds(links, leftFrames: leftFrames, rightFrames: rightFrames)

            ZStack(alignment: .topLeading) {
                ForEach(Array(links.enumerated()), id: \.element.id) { index, link in
                    let e = ends[index]
                    ribbon(from: e.left, to: e.right, x0: x0, x1: x1)
                        .fill(bandColor(link).opacity(0.22))
                    ribbon(from: e.left, to: e.right, x0: x0, x1: x1)
                        .stroke(bandColor(link).opacity(0.35), lineWidth: 1)
                    let thin = min(e.left.height, e.right.height) < 24
                    Text(watts(link.watts))
                        .scaledFont(thin ? .caption : .callout, weight: .semibold, monospacedDigit: true)
                        .foregroundStyle(thin ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                        .fixedSize()
                        // On a thin band the number sits just outside it.
                        .position(x: (x0 + x1) / 2,
                                  y: thin ? max(8, min(e.left.minY, e.right.minY) - 9)
                                          : (e.left.midY + e.right.midY) / 2)
                }
                ForEach(leftNodes, id: \.rawValue) { node in tile(node, frame: leftFrames[node]!) }
                ForEach(rightNodes, id: \.rawValue) { node in tile(node, frame: rightFrames[node]!) }
            }
        }
    }

    private let bandGap: CGFloat = 4
    /// Icon + label + watts at large text sizes.
    @ScaledMetric(relativeTo: .caption) private var minTile: CGFloat = 70

    private func tile(_ node: Link.Node, frame: CGRect) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon(node))
                .scaledFont(.title3, weight: .medium)
                .foregroundStyle(tint(node))
            Text(label(node))
                .scaledFont(.caption2, weight: .medium)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if node == .adapter, let rated = data.adapterRatedWatts {
                Text("\(Int(rated.rounded()))W")
                    .scaledFont(.caption, weight: .semibold, monospacedDigit: true)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: frame.width, height: frame.height)
        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .position(x: frame.midX, y: frame.midY)
    }

    // MARK: - Geometry

    /// Stack a column of tiles; heights follow their watts (min 46 pt).
    private func stack(_ nodes: [Link.Node], links: [Link], side: KeyPath<Link, Link.Node>,
                       height: CGFloat, x: CGFloat) -> [Link.Node: CGRect] {
        let gap: CGFloat = 8
        let usable = height - gap * CGFloat(max(0, nodes.count - 1))
        let total = max(nodes.reduce(0) { $0 + wattsThrough($1, links, side) }, 0.1)
        var heights = nodes.map { max(minTile, usable * CGFloat(wattsThrough($0, links, side) / total)) }
        // Too tall: take the overflow from the big tiles, never below the minimum.
        var over = heights.reduce(0, +) - usable
        while over > 0.5, let i = heights.indices.max(by: { heights[$0] < heights[$1] }),
              heights[i] > minTile {
            let cut = min(over, heights[i] - minTile)
            heights[i] -= cut
            over -= cut
        }
        var y: CGFloat = 0
        var result: [Link.Node: CGRect] = [:]
        for (node, h) in zip(nodes, heights) {
            result[node] = CGRect(x: x, y: y, width: tileWidth, height: h)
            y += h + gap
        }
        return result
    }

    /// Left end: the link's slice of its source tile. Right end: its slice of
    /// the destination tile (the whole tile when it has one source).
    private func bandEnds(_ links: [Link], leftFrames: [Link.Node: CGRect],
                          rightFrames: [Link.Node: CGRect]) -> [(left: CGRect, right: CGRect)] {
        var lUsed: [Link.Node: CGFloat] = [:], rUsed: [Link.Node: CGFloat] = [:]
        return links.map { link in
            let lf = leftFrames[link.from]!, rf = rightFrames[link.to]!
            let lh = lf.height * CGFloat(link.watts / max(wattsThrough(link.from, links, \.from), 0.1))
            let rh = rf.height * CGFloat(link.watts / max(wattsThrough(link.to, links, \.to), 0.1))
            let l = CGRect(x: 0, y: lf.minY + (lUsed[link.from] ?? 0), width: 0, height: lh)
            let r = CGRect(x: 0, y: rf.minY + (rUsed[link.to] ?? 0), width: 0, height: rh)
            lUsed[link.from, default: 0] += lh
            rUsed[link.to, default: 0] += rh
            return (l, r)
        }
    }

    /// A band with softly rounded ends and S-curved edges.
    private func ribbon(from l: CGRect, to r: CGRect, x0: CGFloat, x1: CGFloat) -> Path {
        let rad = min(12, l.height / 2, r.height / 2)
        let mid = (x0 + x1) / 2
        var p = Path()
        p.move(to: CGPoint(x: x0 + rad, y: l.minY))
        p.addCurve(to: CGPoint(x: x1 - rad, y: r.minY),
                   control1: CGPoint(x: mid, y: l.minY), control2: CGPoint(x: mid, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: x1, y: r.minY + rad), control: CGPoint(x: x1, y: r.minY))
        p.addLine(to: CGPoint(x: x1, y: r.maxY - rad))
        p.addQuadCurve(to: CGPoint(x: x1 - rad, y: r.maxY), control: CGPoint(x: x1, y: r.maxY))
        p.addCurve(to: CGPoint(x: x0 + rad, y: l.maxY),
                   control1: CGPoint(x: mid, y: r.maxY), control2: CGPoint(x: mid, y: l.maxY))
        p.addQuadCurve(to: CGPoint(x: x0, y: l.maxY - rad), control: CGPoint(x: x0, y: l.maxY))
        p.addLine(to: CGPoint(x: x0, y: l.minY + rad))
        p.addQuadCurve(to: CGPoint(x: x0 + rad, y: l.minY), control: CGPoint(x: x0, y: l.minY))
        p.closeSubpath()
        return p
    }

    /// Coloured by where the power goes: into the battery green, into the Mac blue.
    private func bandColor(_ link: Link) -> Color {
        link.to == .battery ? Brand.greenBright : Color(red: 0.45, green: 0.62, blue: 0.95)
    }

    // MARK: - Labels

    private func distinct(_ nodes: [Link.Node]) -> [Link.Node] {
        var seen: [Link.Node] = []
        for n in nodes where !seen.contains(n) { seen.append(n) }
        return seen
    }

    private func wattsThrough(_ node: Link.Node, _ links: [Link], _ side: KeyPath<Link, Link.Node>) -> Double {
        links.filter { $0[keyPath: side] == node }.reduce(0) { $0 + $1.watts }
    }

    private func icon(_ node: Link.Node) -> String {
        switch node {
        case .adapter: return "powerplug.fill"
        case .battery: return data.direction == .charging ? "battery.100percent.bolt" : "battery.75percent"
        case .mac: return "laptopcomputer"
        }
    }

    private func label(_ node: Link.Node) -> String {
        switch node {
        case .adapter: return String(localized: "Adapter")
        case .battery: return String(localized: "Battery")
        case .mac: return "Mac"
        }
    }

    private func tint(_ node: Link.Node) -> Color {
        switch node {
        case .adapter: return Brand.greenBright
        case .battery: return data.direction == .charging ? Brand.greenBright : Color.primary.opacity(0.8)
        case .mac: return Color.primary.opacity(0.8)
        }
    }

    private func watts(_ value: Double) -> String {
        value >= 10 ? String(format: "%.1f W", value) : String(format: "%.2f W", value)
    }

    private var emptyText: String {
        data.adapterRatedWatts == nil
            ? String(localized: "Nothing is drawing power right now.")
            : String(localized: "Adapter connected — measuring…")
    }

    /// One line for the cases the bands can't say on their own.
    private var note: String? {
        if data.direction == .discharging, data.adapterRatedWatts != nil {
            return String(localized: "Plugged in, but running on battery: Wattly is draining it to your charge limit.")
        }
        if data.direction == .idle, data.adapterRatedWatts != nil {
            return String(localized: "The battery is resting — not charging or draining.")
        }
        return nil
    }
}
