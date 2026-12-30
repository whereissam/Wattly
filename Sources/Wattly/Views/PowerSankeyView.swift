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
        return links
    }

    private let tileWidth: CGFloat = 52
    private let gap: CGFloat = 8

    var body: some View {
        let links = Self.links(for: data)
        VStack(alignment: .leading, spacing: 8) {
            if links.isEmpty {
                Text(emptyText)
                    .scaledFont(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 90)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                diagram(links)
                    .frame(height: 200)
            }
            if let note {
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

    private func diagram(_ links: [Link]) -> some View {
        GeometryReader { geo in
            let total = reference(links)
            let height = geo.size.height
            let usable = height - gap * CGFloat(max(0, distinct(links.map(\.to)).count - 1))
            let leftNodes = distinct(links.map(\.from))
            let rightNodes = distinct(links.map(\.to))
            let leftFrames = frames(for: leftNodes, links: links, side: \.from, total: total, height: height)
            let rightFrames = frames(for: rightNodes, links: links, side: \.to, total: total, height: height)
            let bandLeft = tileWidth
            let bandRight = geo.size.width - tileWidth

            ZStack(alignment: .topLeading) {
                // Bands, stacked in the same order on both ends.
                let bands = bandRects(links: links, leftFrames: leftFrames, rightFrames: rightFrames,
                                      total: total, usable: usable)
                ForEach(Array(links.enumerated()), id: \.element.id) { index, link in
                    let b = bands[index]
                    ribbon(from: b.left, to: b.right, x0: bandLeft, x1: bandRight)
                        .fill(LinearGradient(colors: [bandColor(link).opacity(0.16), bandColor(link).opacity(0.34)],
                                             startPoint: .leading, endPoint: .trailing))
                    Text(watts(link.watts))
                        .scaledFont(.callout, weight: .semibold, monospacedDigit: true)
                        .fixedSize()
                        .position(x: (bandLeft + bandRight) / 2, y: (b.left.midY + b.right.midY) / 2)
                }

                ForEach(leftNodes, id: \.rawValue) { node in
                    tile(node, total: wattsThrough(node, links, \.from), frame: leftFrames[node]!, x: 0)
                }
                ForEach(rightNodes, id: \.rawValue) { node in
                    tile(node, total: wattsThrough(node, links, \.to), frame: rightFrames[node]!, x: bandRight)
                }
            }
        }
    }

    private func tile(_ node: Link.Node, total: Double, frame: CGRect, x: CGFloat) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon(node))
                .scaledFont(.callout, weight: .semibold)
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
        .frame(width: tileWidth - 4, height: max(frame.height, 44))
        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .position(x: x + tileWidth / 2, y: frame.midY)
    }

    // MARK: - Geometry

    /// Each node gets height in proportion to its watts (min 44 pt for the tile).
    private func frames(for nodes: [Link.Node], links: [Link], side: KeyPath<Link, Link.Node>,
                        total: Double, height: CGFloat) -> [Link.Node: CGRect] {
        let usable = height - gap * CGFloat(max(0, nodes.count - 1))
        var y: CGFloat = 0
        var result: [Link.Node: CGRect] = [:]
        if side == \Link.from, nodes.count == 1, let only = nodes.first {
            return [only: CGRect(x: 0, y: 0, width: tileWidth, height: height)]
        }
        for node in nodes {
            let share = wattsThrough(node, links, side) / total
            let h = max(52, usable * CGFloat(share))
            result[node] = CGRect(x: 0, y: y, width: tileWidth, height: h)
            y += h + gap
        }
        // Centre the column vertically.
        let shift = max(0, (height - (y - gap)) / 2)
        for (node, f) in result { result[node] = f.offsetBy(dx: 0, dy: shift) }
        y += shift
        // Scale back into the available height if the minimums pushed it over.
        let used = y - gap
        if used > height {
            let k = height / used
            for (node, f) in result {
                result[node] = CGRect(x: 0, y: f.minY * k, width: f.width, height: f.height * k)
            }
        }
        return result
    }

    /// Band ends: each link's slice inside its source and destination tiles.
    private func bandRects(links: [Link], leftFrames: [Link.Node: CGRect], rightFrames: [Link.Node: CGRect],
                           total: Double, usable: CGFloat) -> [(left: CGRect, right: CGRect)] {
        var leftOffset: [Link.Node: CGFloat] = [:]
        var rightOffset: [Link.Node: CGFloat] = [:]
        return links.map { link in
            let lf = leftFrames[link.from]!, rf = rightFrames[link.to]!
            let thick = max(4, usable * CGFloat(link.watts / total))
            let lStack = links.filter { $0.from == link.from }.reduce(0) { $0 + max(4, usable * CGFloat($1.watts / total)) }
            let rStack = links.filter { $0.to == link.to }.reduce(0) { $0 + max(4, usable * CGFloat($1.watts / total)) }
            let lh = thick, rh = thick
            let ly = lf.midY - lStack / 2 + (leftOffset[link.from] ?? 0)
            let ry = rf.midY - rStack / 2 + (rightOffset[link.to] ?? 0)
            leftOffset[link.from, default: 0] += lh
            rightOffset[link.to, default: 0] += rh
            return (CGRect(x: 0, y: ly, width: 0, height: lh), CGRect(x: 0, y: ry, width: 0, height: rh))
        }
    }

    /// Band widths are a share of this: the adapter's rating (or 30 W), so a
    /// 10 W draw on a 68 W adapter is a thin band, not the whole box.
    private func reference(_ links: [Link]) -> Double {
        max(links.reduce(0) { $0 + $1.watts }, data.adapterRatedWatts ?? 0, 30)
    }

    /// Coloured by where the power goes: into the battery green, into the Mac blue.
    private func bandColor(_ link: Link) -> Color {
        link.to == .battery ? Brand.greenBright : Color(red: 0.45, green: 0.62, blue: 0.95)
    }

    private func ribbon(from l: CGRect, to r: CGRect, x0: CGFloat, x1: CGFloat) -> Path {
        var p = Path()
        let mid = (x0 + x1) / 2
        p.move(to: CGPoint(x: x0, y: l.minY))
        p.addCurve(to: CGPoint(x: x1, y: r.minY), control1: CGPoint(x: mid, y: l.minY), control2: CGPoint(x: mid, y: r.minY))
        p.addLine(to: CGPoint(x: x1, y: r.maxY))
        p.addCurve(to: CGPoint(x: x0, y: l.maxY), control1: CGPoint(x: mid, y: r.maxY), control2: CGPoint(x: mid, y: l.maxY))
        p.closeSubpath()
        return p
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
