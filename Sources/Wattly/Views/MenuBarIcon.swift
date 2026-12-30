import SwiftUI
import os
import WattlyKit

private let logger = Logger(subsystem: BundleIDs.app, category: "MenuBarIcon")

// MARK: - Icon Style

enum MenuBarIconStyle: String, CaseIterable, Identifiable {
    // Drawn by Wattly (MenuBarGlyph), built on the app icon: a battery holding
    // at a dotted limit line.
    case wattly = "Wattly"
    case limitBattery = "Limit Battery"
    case ring = "Ring"
    case bar = "Bar"
    case number = "Number"
    case segments = "Segments"
    // SF Symbols.
    case batteryLevel = "Battery Level"
    case batteryBolt = "Battery Bolt"
    case circle = "Circle"
    case leaf = "Leaf"

    var id: String { rawValue }

    /// Whether Wattly draws this style itself (see `MenuBarGlyph`).
    var isCustomDrawn: Bool {
        switch self {
        case .wattly, .limitBattery, .ring, .bar, .number, .segments: return true
        case .batteryLevel, .batteryBolt, .circle, .leaf: return false
        }
    }

    /// SF Symbol name used in the style picker preview.
    var previewIcon: String {
        switch self {
        case .batteryLevel: return "battery.75percent"
        case .batteryBolt: return "battery.100percent.bolt"
        case .circle: return "circle.inset.filled"
        case .leaf: return "leaf.fill"
        case .wattly, .limitBattery: return "battery.75percent"
        case .ring: return "circle.dashed"
        case .bar: return "minus"
        case .number: return "number.square.fill"
        case .segments: return "chart.bar.fill"
        }
    }

    /// SF Symbol name for the given battery state.
    func iconName(percent: Int, isCharging: Bool, limitActive: Bool, heatActive: Bool) -> String {
        if heatActive { return "thermometer.sun.fill" }

        switch self {
        case .batteryLevel:
            if isCharging { return "battery.100percent.bolt" }
            if limitActive { return "battery.75percent.circle" }
            switch percent {
            case 0..<13: return "battery.0percent"
            case 13..<38: return "battery.25percent"
            case 38..<63: return "battery.50percent"
            case 63..<88: return "battery.75percent"
            default: return "battery.100percent"
            }

        case .batteryBolt:
            if isCharging { return "battery.100percent.bolt" }
            if limitActive { return "bolt.slash.fill" }
            return "bolt.fill"

        case .circle:
            if isCharging { return "circle.circle.fill" }
            if limitActive { return "circle.inset.filled" }
            switch percent {
            case 0..<25: return "circle.bottomhalf.filled"
            case 25..<75: return "circle.lefthalf.filled"
            default: return "circle.fill"
            }

        case .leaf:
            if isCharging { return "leaf.arrow.circlepath" }
            if limitActive { return "leaf.circle.fill" }
            return "leaf.fill"

        // Fallback symbol for the drawn styles (used only if drawing fails).
        case .wattly, .limitBattery, .segments, .number, .bar, .ring:
            return "battery.75percent"
        }
    }
}

// MARK: - Drawn glyphs

/// Template images for the drawn menu bar styles. Everything is drawn in black
/// and marked as a template, so macOS tints it for light/dark menu bars; parts
/// that cross the battery fill are knocked out so they stay visible.
enum MenuBarGlyph {
    /// - Parameters:
    ///   - limit: the charge limit to mark, or nil when no limit is active.
    ///   - scale: 1 for the menu bar; larger for previews.
    /// - Returns: nil for SF Symbol styles and while heat protection is active
    ///   (the thermometer symbol is shown then).
    static func image(style: MenuBarIconStyle, percent: Int, limit: Int?,
                      isCharging: Bool, heatActive: Bool, scale: CGFloat = 1) -> NSImage? {
        guard style.isCustomDrawn, !heatActive else { return nil }
        let level = CGFloat(max(0, min(percent, 100))) / 100
        let mark = limit.map { CGFloat(max(0, min($0, 100))) / 100 }
        let base = baseSize(style)
        let size = NSSize(width: base.width * scale, height: base.height * scale)

        let image = NSImage(size: size, flipped: true) { _ in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            cg.scaleBy(x: scale, y: scale)
            cg.setFillColor(NSColor.black.cgColor)
            cg.setStrokeColor(NSColor.black.cgColor)
            switch style {
            case .wattly: drawVertical(cg, level: level, mark: mark, charging: isCharging)
            case .limitBattery: drawHorizontal(cg, level: level, mark: mark, charging: isCharging)
            case .ring: drawRing(cg, level: level, mark: mark, charging: isCharging)
            case .bar: drawBar(cg, level: level, mark: mark)
            case .number: drawNumber(cg, percent: percent, charging: isCharging)
            case .segments: drawSegments(cg, level: level, charging: isCharging)
            default: return false
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Battery \(percent)%"
        return image
    }

    private static func baseSize(_ style: MenuBarIconStyle) -> NSSize {
        switch style {
        case .wattly: return NSSize(width: 15, height: 18)
        case .limitBattery: return NSSize(width: 26, height: 16)
        case .ring: return NSSize(width: 18, height: 18)
        case .bar: return NSSize(width: 24, height: 14)
        case .number: return NSSize(width: 24, height: 15)
        case .segments: return NSSize(width: 19, height: 14)
        default: return NSSize(width: 18, height: 18)
        }
    }

    /// Dotted line, knocked out where it crosses the fill so it reads on top of it.
    private static func dotted(_ cg: CGContext, from a: CGPoint, to b: CGPoint, knockout: Bool) {
        cg.saveGState()
        if knockout { cg.setBlendMode(.destinationOut) }
        cg.setLineWidth(1.6)
        cg.setLineCap(.round)
        cg.setLineDash(phase: 0, lengths: [0.01, 3])
        cg.move(to: a); cg.addLine(to: b); cg.strokePath()
        cg.restoreGState()
    }

    private static func bolt(_ cg: CGContext, center c: CGPoint, height h: CGFloat, knockout: Bool) {
        let w = h * 0.62
        let path = CGMutablePath()
        path.move(to: CGPoint(x: c.x + w * 0.12, y: c.y - h / 2))
        path.addLine(to: CGPoint(x: c.x - w / 2, y: c.y + h * 0.08))
        path.addLine(to: CGPoint(x: c.x - w * 0.02, y: c.y + h * 0.08))
        path.addLine(to: CGPoint(x: c.x - w * 0.12, y: c.y + h / 2))
        path.addLine(to: CGPoint(x: c.x + w / 2, y: c.y - h * 0.08))
        path.addLine(to: CGPoint(x: c.x + w * 0.02, y: c.y - h * 0.08))
        path.closeSubpath()
        cg.saveGState()
        if knockout { cg.setBlendMode(.destinationOut) }
        cg.addPath(path); cg.fillPath()
        cg.restoreGState()
    }

    /// The app icon: an upright cell with a cap, filled from the bottom, dotted line at the limit.
    private static func drawVertical(_ cg: CGContext, level: CGFloat, mark: CGFloat?, charging: Bool) {
        let body = CGRect(x: 3.25, y: 2.75, width: 8.5, height: 14.5)
        cg.addPath(CGPath(roundedRect: CGRect(x: 5.5, y: 0.5, width: 4, height: 1.75),
                          cornerWidth: 0.6, cornerHeight: 0.6, transform: nil))
        cg.fillPath()
        cg.setLineWidth(1.5)
        cg.addPath(CGPath(roundedRect: body, cornerWidth: 2.6, cornerHeight: 2.6, transform: nil))
        cg.strokePath()
        let inner = body.insetBy(dx: 2, dy: 2)
        let fillH = inner.height * level
        let fill = CGRect(x: inner.minX, y: inner.maxY - fillH, width: inner.width, height: fillH)
        cg.addPath(CGPath(roundedRect: fill, cornerWidth: 1, cornerHeight: 1, transform: nil))
        cg.fillPath()
        if let mark {
            let y = inner.maxY - inner.height * mark
            let inFill = mark <= level
            dotted(cg, from: CGPoint(x: 0.8, y: y), to: CGPoint(x: body.minX - 1.2, y: y), knockout: false)
            dotted(cg, from: CGPoint(x: body.maxX + 1.2, y: y), to: CGPoint(x: 14.2, y: y), knockout: false)
            dotted(cg, from: CGPoint(x: inner.minX + 0.8, y: y), to: CGPoint(x: inner.maxX - 0.8, y: y), knockout: inFill)
        }
        if charging {
            bolt(cg, center: CGPoint(x: body.midX, y: body.midY), height: 8, knockout: level > 0.45)
        }
    }

    /// A sideways battery like macOS's own, with the limit as a dotted vertical line.
    private static func drawHorizontal(_ cg: CGContext, level: CGFloat, mark: CGFloat?, charging: Bool) {
        let body = CGRect(x: 0.75, y: 2.75, width: 21.5, height: 10.5)
        cg.setLineWidth(1.4)
        cg.addPath(CGPath(roundedRect: body, cornerWidth: 3, cornerHeight: 3, transform: nil))
        cg.strokePath()
        cg.addPath(CGPath(roundedRect: CGRect(x: 23.2, y: 6, width: 1.8, height: 4),
                          cornerWidth: 0.8, cornerHeight: 0.8, transform: nil))
        cg.fillPath()
        let inner = body.insetBy(dx: 2, dy: 2)
        let fill = CGRect(x: inner.minX, y: inner.minY, width: inner.width * level, height: inner.height)
        cg.addPath(CGPath(roundedRect: fill, cornerWidth: 1.2, cornerHeight: 1.2, transform: nil))
        cg.fillPath()
        if let mark {
            let x = inner.minX + inner.width * mark
            dotted(cg, from: CGPoint(x: x, y: 0.6), to: CGPoint(x: x, y: body.minY - 1.2), knockout: false)
            dotted(cg, from: CGPoint(x: x, y: body.maxY + 1.2), to: CGPoint(x: x, y: 15.4), knockout: false)
            dotted(cg, from: CGPoint(x: x, y: inner.minY + 0.6), to: CGPoint(x: x, y: inner.maxY - 0.6),
                   knockout: mark <= level)
        }
        if charging {
            bolt(cg, center: CGPoint(x: body.midX, y: body.midY), height: 8, knockout: level > 0.5)
        }
    }

    /// Progress ring from 12 o'clock, a dot outside it at the limit, bolt inside while charging.
    private static func drawRing(_ cg: CGContext, level: CGFloat, mark: CGFloat?, charging: Bool) {
        let c = CGPoint(x: 9, y: 9), r: CGFloat = 6.2
        cg.setLineWidth(2.2)
        cg.saveGState()
        cg.setAlpha(0.3)
        cg.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        cg.strokePath()
        cg.restoreGState()
        if level > 0 {
            cg.setLineCap(.round)
            let start = -CGFloat.pi / 2
            cg.addArc(center: c, radius: r, startAngle: start, endAngle: start + 2 * .pi * level, clockwise: false)
            cg.strokePath()
        }
        if let mark {
            let a = -CGFloat.pi / 2 + 2 * .pi * mark
            let p = CGPoint(x: c.x + cos(a) * (r + 2.4), y: c.y + sin(a) * (r + 2.4))
            cg.fillEllipse(in: CGRect(x: p.x - 1.05, y: p.y - 1.05, width: 2.1, height: 2.1))
        }
        if charging {
            bolt(cg, center: c, height: 7, knockout: false)
        }
    }

    /// Minimal: a thin bar with a tick at the limit.
    private static func drawBar(_ cg: CGContext, level: CGFloat, mark: CGFloat?) {
        let track = CGRect(x: 1, y: 4.75, width: 22, height: 4.5)
        cg.saveGState()
        cg.setAlpha(0.3)
        cg.addPath(CGPath(roundedRect: track, cornerWidth: 2.25, cornerHeight: 2.25, transform: nil))
        cg.fillPath()
        cg.restoreGState()
        let fill = CGRect(x: track.minX, y: track.minY, width: max(track.height, track.width * level), height: track.height)
        cg.addPath(CGPath(roundedRect: fill, cornerWidth: 2.25, cornerHeight: 2.25, transform: nil))
        cg.fillPath()
        if let mark {
            let x = track.minX + track.width * mark
            cg.saveGState()
            cg.setBlendMode(.destinationOut)
            cg.fill(CGRect(x: x - 1.6, y: track.minY - 0.5, width: 3.2, height: track.height + 1))
            cg.restoreGState()
            cg.addPath(CGPath(roundedRect: CGRect(x: x - 0.7, y: 1, width: 1.4, height: 12),
                              cornerWidth: 0.7, cornerHeight: 0.7, transform: nil))
            cg.fillPath()
        }
    }

    /// The percentage cut out of a filled badge; an outlined badge while charging.
    private static func drawNumber(_ cg: CGContext, percent: Int, charging: Bool) {
        let rect = CGRect(x: 0.75, y: 0.75, width: 22.5, height: 13.5)
        let shape = CGPath(roundedRect: rect, cornerWidth: 4, cornerHeight: 4, transform: nil)
        let text = NSAttributedString(string: "\(percent)", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: percent >= 100 ? 9 : 10.5, weight: .bold),
            .foregroundColor: NSColor.black,
        ])
        let ts = text.size()
        let origin = CGPoint(x: rect.midX - ts.width / 2, y: rect.midY - ts.height / 2)
        if charging {
            cg.setLineWidth(1.4)
            cg.addPath(shape); cg.strokePath()
            text.draw(at: origin)
        } else {
            cg.addPath(shape); cg.fillPath()
            cg.saveGState()
            cg.setBlendMode(.destinationOut)
            text.draw(at: origin)
            cg.restoreGState()
        }
    }

    /// Five cells that light up 20% at a time; while charging the next cell is outlined.
    private static func drawSegments(_ cg: CGContext, level: CGFloat, charging: Bool) {
        let lit = Int((level * 5).rounded(.up))
        for i in 0..<5 {
            let rect = CGRect(x: 0.75 + CGFloat(i) * 3.6, y: 1.5, width: 2.6, height: 11)
            let path = CGPath(roundedRect: rect, cornerWidth: 1.1, cornerHeight: 1.1, transform: nil)
            if i < lit {
                cg.addPath(path); cg.fillPath()
            } else if charging && i == lit {
                cg.setLineWidth(1)
                cg.addPath(CGPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 0.9,
                                  cornerHeight: 0.9, transform: nil))
                cg.strokePath()
            } else {
                cg.saveGState(); cg.setAlpha(0.28)
                cg.addPath(path); cg.fillPath()
                cg.restoreGState()
            }
        }
    }
}

// MARK: - Menu Bar Icon

/// Dynamic menu bar icon showing battery state.
/// Optionally displays percent and/or wattage text next to the icon.
struct MenuBarIcon: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        let percent = viewModel.batteryStatus?.currentPercent ?? 0
        let isCharging = viewModel.batteryStatus?.isCharging ?? false
        let limitActive = viewModel.controlState?.isActive ?? false
        let heatActive = viewModel.controlState?.isHeatProtectionActive ?? false
        let style = viewModel.resolvedIconStyle
        let icon = iconName(
            style: style,
            percent: percent,
            isCharging: isCharging,
            limitActive: limitActive,
            heatActive: heatActive
        )

        let _ = logger.debug("""
            MenuBarIcon.body evaluated — \
            batteryStatus=\(viewModel.batteryStatus != nil ? "loaded" : "nil", privacy: .public), \
            percent=\(percent), isCharging=\(isCharging), \
            limitActive=\(limitActive), heatActive=\(heatActive), \
            icon=\(icon, privacy: .public), \
            showPercent=\(viewModel.showPercentInMenuBar), \
            showWatts=\(viewModel.showWattsInMenuBar)
            """)

        HStack(spacing: viewModel.menuBarItemSpacing) {
            Image(systemName: icon)
            .font(.system(size: 14))

            if viewModel.showMenuBarSparkline, viewModel.recentBatteryLevels.count >= 2 {
                MenuBarSparkline(levels: viewModel.recentBatteryLevels)
                    .frame(width: 26, height: 12)
            }

            if viewModel.showPercentInMenuBar {
                if viewModel.showHardwarePercent,
                   let raw = viewModel.batteryStatus?.rawPercent, raw != percent {
                    Text("\(percent)%(\(raw)%)")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                } else {
                    Text("\(percent)%")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                }
            }

            if viewModel.showWattsInMenuBar, let watts = viewModel.currentWatts {
                Text(String(format: "%.0fW", watts))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
            }
        }
    }

    private func iconName(
        style: MenuBarIconStyle,
        percent: Int,
        isCharging: Bool,
        limitActive: Bool,
        heatActive: Bool
    ) -> String {
        style.iconName(percent: percent, isCharging: isCharging, limitActive: limitActive, heatActive: heatActive)
    }
}

// MARK: - Menu Bar Sparkline

/// A tiny line chart of recent battery levels, drawn to fit the menu bar.
/// Auto-scales to the observed min/max so small changes stay visible.
struct MenuBarSparkline: View {
    let levels: [Int]

    var body: some View {
        Canvas { context, size in
            guard levels.count >= 2 else { return }

            let values = levels.map { Double($0) }
            let minV = values.min() ?? 0
            let maxV = values.max() ?? 100
            // Pad a flat series so it draws as a centered horizontal line.
            let span = max(maxV - minV, 1)
            let stepX = size.width / CGFloat(values.count - 1)
            let inset: CGFloat = 1.5
            let usableH = size.height - inset * 2

            func point(_ i: Int) -> CGPoint {
                let x = CGFloat(i) * stepX
                let norm = (values[i] - minV) / span      // 0…1, higher = fuller
                let y = inset + usableH * (1 - norm)       // invert: top = full
                return CGPoint(x: x, y: y)
            }

            var path = Path()
            path.move(to: point(0))
            for i in 1..<values.count { path.addLine(to: point(i)) }

            context.stroke(
                path,
                with: .color(.primary),
                style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round)
            )

            // Dot on the latest sample for emphasis.
            let last = point(values.count - 1)
            let dot = Path(ellipseIn: CGRect(x: last.x - 1.5, y: last.y - 1.5, width: 3, height: 3))
            context.fill(dot, with: .color(.primary))
        }
        .accessibilityHidden(true)
    }
}
